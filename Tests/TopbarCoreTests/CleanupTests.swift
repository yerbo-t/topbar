import XCTest
@testable import TopbarCore

final class CleanupTests: XCTestCase {
    private func process(_ pid: Int32, _ command: String, parent: Int32 = 1, uid: UInt32 = 501, age: Int = 7200) -> Cleanup.Process {
        .init(pid: pid, parent: parent, uid: uid, age: age, command: command)
    }

    private let shell = "/u/Library/Caches/ms-playwright/x/chrome-headless-shell"

    private func groups(_ list: [Cleanup.Process]) -> [Cleanup.Group] { Cleanup.groups(list, uid: 501, own: 999) }

    func testParsesPsLines() {
        let parsed = Cleanup.processes(ps: "  12     1   501 01-02:03:04 node /a/next dev -p 3017\n  13 12 501 05:06 next-server (v16)\nмусор")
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
        XCTAssertTrue(Cleanup.isSame(was, process(70, "node /a/vite", age: 503)))
        XCTAssertFalse(Cleanup.isSame(was, process(70, "node /a/vite", age: 2)))
        XCTAssertFalse(Cleanup.isSame(was, process(70, "node /a/other", age: 600)))
    }

    func testCacheListStaysInsideHome() {
        for cache in Cleanup.caches {
            XCTAssertFalse(cache.path.hasPrefix("/"), cache.path)
            XCTAssertFalse(cache.path.contains(".."), cache.path)
            XCTAssertGreaterThanOrEqual(cache.path.split(separator: "/").count, 2, cache.path)
        }
    }

    func testTexts() {
        XCTAssertEqual(Cleanup.sizeText(5_476_000_000), "5,1 ГБ")
        XCTAssertEqual(Cleanup.sizeText(419_430_400), "400 МБ")
        XCTAssertEqual(Cleanup.ageText(7 * 86400), "7 дн")
        XCTAssertEqual(Cleanup.ageText(3700), "1 ч")
    }
}
