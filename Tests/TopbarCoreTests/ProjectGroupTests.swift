import XCTest
@testable import TopbarCore

final class ProjectGroupTests: XCTestCase {
    private func session(_ id: String, root: String, name: String? = nil, branch: String? = "main", _ status: SessionStatus = .idle,
                         seen: TimeInterval = 0, action: String = "", host: String? = "Ghostty") -> Session {
        Session(sessionId: id, projectRoot: root, project: (root as NSString).lastPathComponent, branch: branch, status: status,
                currentAction: action, pid: 1, processStartedAt: nil, hostApp: host, tty: nil, hints: [:], permissionMode: nil,
                firstSeenAt: Fx.t0.addingTimeInterval(seen), lastEventAt: Fx.t0, running: [], unseenDone: false, queue: [], name: name)
    }

    func testSessionsOfOneFolderShareAGroup() {
        let groups = ProjectGroup.make([session("a", root: "/w/api", name: "A"), session("b", root: "/w/web", name: "B"),
                                        session("c", root: "/w/api", name: "C")])
        XCTAssertEqual(groups.map(\.project), ["api", "web"])
        XCTAssertEqual(groups[0].sessions.map(\.id), ["a", "c"])
    }

    func testProjectWithMostUrgentSessionComesFirst() {
        let groups = ProjectGroup.make([session("a", root: "/w/api", .working), session("b", root: "/w/web", .idle),
                                        session("c", root: "/w/web", .waitingPermission), session("d", root: "/w/docs", .done)])
        XCTAssertEqual(groups.map(\.project), ["web", "docs", "api"])
    }

    func testSessionsInsideAProjectGoByUrgencyThenArrival() {
        let groups = ProjectGroup.make([session("old", root: "/w/api", .idle, seen: 0), session("new", root: "/w/api", .idle, seen: 5),
                                        session("hot", root: "/w/api", .waitingPermission, seen: 9)])
        XCTAssertEqual(groups[0].sessions.map(\.id), ["hot", "old", "new"])
    }

    func testNamedSessionShowsNameWithBranchBeside() {
        let row = ProjectGroup.make([session("a", root: "/w/api", name: "Импорт", branch: "feat/import")])[0].sessions[0]
        XCTAssertEqual(row.title, "Импорт")
        XCTAssertEqual(row.branch, "feat/import")
    }

    func testUnnamedSessionShowsBranchAsTitle() {
        let row = ProjectGroup.make([session("a", root: "/w/api", branch: "main")])[0].sessions[0]
        XCTAssertEqual(row.title, "main")
        XCTAssertNil(row.branch, "ветка уже стоит на месте имени")
    }

    func testUnnamedSessionWithoutBranchSaysSo() {
        XCTAssertEqual(ProjectGroup.make([session("a", root: "/w/api", branch: nil)])[0].sessions[0].title, "без имени")
    }

    func testSameTitleAndBranchAreNumberedByArrival() {
        let rows = ProjectGroup.make([session("late", root: "/w/api", seen: 5), session("early", root: "/w/api", seen: 0),
                                      session("other", root: "/w/api", branch: "dev", seen: 1)])[0].sessions
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.title) }), ["early": "main", "late": "main #2", "other": "dev"])
    }

    func testWaitingAndDoneRowsAreLarge() {
        let rows = ProjectGroup.make([session("w", root: "/w/a", .waitingPermission), session("d", root: "/w/b", .done),
                                      session("r", root: "/w/c", .working), session("i", root: "/w/d", .idle)]).flatMap(\.sessions)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.isLarge) }), ["w": true, "d": true, "r": false, "i": false])
    }

    func testDetailIsActionOrHostApp() {
        let rows = ProjectGroup.make([session("a", root: "/w/a", action: "Edit: x.ts"), session("b", root: "/w/b", host: "VS Code")]).flatMap(\.sessions)
        XCTAssertEqual(rows.map(\.detail), ["Edit: x.ts", "VS Code"])
    }

    func testSameNamedFoldersStaySeparate() {
        let groups = ProjectGroup.make([session("a", root: "/one/app"), session("b", root: "/two/app")])
        XCTAssertEqual(groups.map(\.root), ["/one/app", "/two/app"])
    }
}
