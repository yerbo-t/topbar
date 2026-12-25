import XCTest
@testable import TopbarCore

final class CleanupTests: XCTestCase {
    private func process(_ pid: Int32, _ command: String, parent: Int32 = 1, uid: UInt32 = 501, age: Int = 7200) -> Cleanup.Process {
        .init(pid: pid, parent: parent, uid: uid, age: age, command: command, started: 10_000 - Double(age))
    }

    private let shell = "/u/Library/Caches/ms-playwright/x/chrome-headless-shell"

    private func groups(_ list: [Cleanup.Process]) -> [Cleanup.Group] { Cleanup.groups(list, uid: 501, own: 999) }

    func testParsesPsLines() {
        let parsed = Cleanup.processes(ps: "  12     1   501 01-02:03:04 node /a/next dev -p 3017\n  13 12 501 05:06 next-server (v16)\nмусор", now: 100_000)
        XCTAssertEqual(parsed.map(\.age), [93784, 306])
        XCTAssertEqual(parsed.first?.command, "node /a/next dev -p 3017")
    }

    func testParsesTopMemory() {
        XCTAssertEqual(Cleanup.memory(top: "PID MEM\n12 5146M\n13 2G+\n14 512K-\nPhysMem: 15G used"),
                       [12: 5146 * 1_048_576, 13: 2_147_483_648, 14: 524_288])
    }

    func testTypeCheckTakesServerWithItsWorkers() {
        let found = groups([process(10, "node /b/typescript-language-server --stdio"),
                            process(11, "/v/bin/node /lib/tsserver.js --serverMode partialSemantic", parent: 10),
                            process(12, "node /lib/server.js tsserver.js")])
        XCTAssertEqual(found.map(\.kind), [.typeCheck])
        XCTAssertEqual(found.first?.processes.map(\.pid), [10, 11])
        XCTAssertEqual(found.first?.count, 1)
    }

    func testDevServersAreNotSelectedByDefault() {
        let found = groups([process(20, "node /p/node_modules/.bin/next dev -p 3017"), process(21, "next-server (v16.5.1)", parent: 20),
                            process(22, "node /p/next build")])
        XCTAssertEqual(found.first?.processes.map(\.pid), [20, 21])
        XCTAssertFalse(Cleanup.Kind.devServer.isSelectedByDefault)
    }

    func testFreshHeadlessBrowserIsLeftAlone() {
        let found = groups([process(30, "\(shell) --remote-debugging-port=0", age: 100), process(31, "\(shell) --type=gpu", parent: 30, age: 100),
                            process(40, "\(shell) --remote-debugging-port=0", age: 4000), process(41, "\(shell) --type=gpu", parent: 40, age: 100)])
        XCTAssertEqual(found.first?.processes.map(\.pid), [40, 41])
        XCTAssertEqual(found.first?.count, 1)
    }

    func testOtherUsersAndOwnProcessAreNeverListed() {
        XCTAssertTrue(groups([process(50, "node /a/vite", uid: 0), process(999, "node /a/vite"), process(1, "node /a/vite", parent: 0)]).isEmpty)
    }

    func testOrdinaryProgramsAreNotListed() {
        XCTAssertTrue(groups([process(60, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless"),
                              process(61, "node /a/server.js"), process(62, "/Users/u/.local/bin/claude")]).isEmpty)
    }

    func testReusedPidIsNotTheSameProcess() {
        let was = process(70, "node /a/vite", age: 500)
        var later = was
        later.age = 900
        XCTAssertTrue(Cleanup.isSame(was, later))
        later.started += 400
        XCTAssertFalse(Cleanup.isSame(was, later), "запущен позже — это другой процесс")
        XCTAssertFalse(Cleanup.isSame(was, process(70, "node /a/other", age: 500)))
    }

    func testTypeChecksOfAnOpenSessionAreOfferedSeparatelyAndUnchecked() {
        let list = [process(80, "/u/.local/bin/claude"), process(81, "node /b/typescript-language-server --stdio", parent: 80),
                    process(82, "node /lib/tsserver.js", parent: 81), process(90, "node /b/typescript-language-server --stdio"),
                    process(83, "node /a/vite", parent: 80)]
        func pids(_ found: [Cleanup.Group], _ kind: Cleanup.Kind) -> [Int32]? { found.first { $0.kind == kind }?.processes.map(\.pid) }
        let busy = Cleanup.groups(list, uid: 501, own: 999, busy: [80])
        XCTAssertEqual(pids(busy, .typeCheck), [90])
        XCTAssertEqual(pids(busy, .typeCheckLive), [81, 82])
        XCTAssertNil(pids(busy, .devServer), "прочее, запущенное работающей сессией, не предлагается")
        XCTAssertFalse(Cleanup.Kind.typeCheckLive.isSelectedByDefault)
        XCTAssertEqual(pids(Cleanup.groups(list, uid: 501, own: 999), .typeCheckLive), [81, 82], "про сессию ничего не известно")
        XCTAssertEqual(pids(Cleanup.groups(list, uid: 501, own: 999, idle: [80]), .typeCheck), [81, 82, 90])
    }

    func testSessionThatStartedWorkingKeepsItsTypeChecksUnlessThatRowIsChosen() {
        let list = [process(80, "/u/.local/bin/claude"), process(81, "node /b/typescript-language-server --stdio", parent: 80)]
        let whenIdle = Cleanup.groups(list, uid: 501, own: 999, idle: [80]), whenBusy = Cleanup.groups(list, uid: 501, own: 999, busy: [80])
        XCTAssertTrue(Cleanup.stillWanted(whenIdle, fresh: whenBusy, chosen: [.typeCheck]).isEmpty)
        XCTAssertEqual(Cleanup.stillWanted(whenBusy, fresh: whenBusy, chosen: [.typeCheckLive]).map(\.pid), [81])
        XCTAssertEqual(Cleanup.stillWanted(whenBusy, fresh: whenIdle, chosen: [.typeCheckLive]).map(\.pid), [81])
    }

    func testProductionServerAndBuildsAreNotDevServers() {
        XCTAssertTrue(groups([process(95, "next-server (v16.5.1)", parent: 40), process(96, "node /a/vite build"), process(97, "node /a/vite preview")]).isEmpty)
    }

    func testContainerAgeCountsFromStopNotFromCreation() {
        let now = ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")!
        let out = """
        aa11 2026-12-25T11:00:00.123456789Z 2026-12-01T00:00:00Z
        bb22 2026-12-20T00:00:00.5Z 2026-12-01T00:00:00Z
        cc33 0001-01-01T00:00:00Z 2026-12-25T11:00:00Z
        dd44 0001-01-01T00:00:00Z 2026-12-01T00:00:00Z
        """
        XCTAssertEqual(Cleanup.staleContainers(inspect: out, now: now), ["bb22", "dd44"])
    }

    func testCacheListStaysInsideHome() {
        for cache in Cleanup.caches {
            XCTAssertFalse(cache.path.hasPrefix("/"), cache.path)
            XCTAssertFalse(cache.path.contains(".."), cache.path)
            XCTAssertGreaterThanOrEqual(cache.path.split(separator: "/").count, 2, cache.path)
        }
    }

    func testToolEnvironmentTakesShellPathFirstAndUsualPlacesAfter() {
        let found = Cleanup.toolEnvironment(env: "шум из .zshrc\nHOME=/u\nDOCKER_HOST=unix:///u/d.sock\nSECRET=x\nPATH=/u/.fnm/bin:/usr/bin:relative\n", home: "/u")
        let path = found["PATH", default: ""].split(separator: ":")
        XCTAssertEqual(path.first, "/u/.fnm/bin")
        XCTAssertFalse(path.contains("relative"))
        XCTAssertEqual(path.filter { $0 == "/usr/bin" }.count, 1)
        XCTAssertEqual(found["DOCKER_HOST"], "unix:///u/d.sock")
        XCTAssertNil(found["SECRET"], "из оболочки берётся только нужное")
    }

    func testToolEnvironmentWithoutShellAnswerStillHasUsualPlaces() {
        XCTAssertTrue(Cleanup.toolEnvironment(env: "", home: "/u")["PATH", default: ""].contains("/opt/homebrew/bin"))
    }

    func testTexts() {
        XCTAssertEqual(Cleanup.sizeText(5_476_000_000), "5,1 ГБ")
        XCTAssertEqual(Cleanup.sizeText(419_430_400), "400 МБ")
        XCTAssertEqual(Cleanup.ageText(7 * 86400), "7 дн")
        XCTAssertEqual(Cleanup.ageText(3700), "1 ч")
    }
}
