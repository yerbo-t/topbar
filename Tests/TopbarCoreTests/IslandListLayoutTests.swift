import CoreGraphics
import XCTest
@testable import TopbarCore

final class IslandListLayoutTests: XCTestCase {
    /// `large` крупных строк и `compact` однострочных, по `perProject` сессий на проект.
    private func groups(large: Int, compact: Int, perProject: Int = 1) -> [ProjectGroup] {
        let statuses = Array(repeating: SessionStatus.waitingPermission, count: large) + Array(repeating: .idle, count: compact)
        let sessions = statuses.enumerated().map { index, status in
            Session(sessionId: "s\(index)", projectRoot: "/w/p\(index / perProject)", project: "p\(index / perProject)", branch: "main",
                    status: status, currentAction: "", pid: 1, processStartedAt: nil, hostApp: nil, tty: nil, hints: [:], permissionMode: nil,
                    firstSeenAt: Fx.t0, lastEventAt: Fx.t0, running: [], unseenDone: false, queue: [], name: "n\(index)")
        }
        return ProjectGroup.make(sessions)
    }

    private func layout(_ groups: [ProjectGroup], player: Bool = true, usage: Int = 0, screen: CGFloat = 982) -> IslandListLayout {
        IslandListLayout.make(groups: groups, hasPlayer: player, usageMeters: usage, notchHeight: 32, screenHeight: screen)
    }

    func testFullIslandIs880Wide() {
        // Панель: 28 + 135 + 44 + 270 под вкладку; список 326 ниже.
        let result = layout(groups(large: 3, compact: 3))
        XCTAssertEqual(result.width, 880)
        XCTAssertEqual(result.height, 491)
        XCTAssertEqual(result.tabHeight, 270)
        XCTAssertFalse(result.scrolls)
    }

    func testSessionsOfOneProjectHaveNoGapBetweenThem() {
        // Восемь строк в четырёх проектах: промежутков три, а не семь.
        XCTAssertEqual(layout(groups(large: 3, compact: 5, perProject: 2)).listContent, 390)
    }

    func testManySessionsStopAtSixtyPercentOfScreenAndScroll() {
        let result = layout(groups(large: 0, compact: 20))
        XCTAssertEqual(result.height, 557, "вместе с вырезом 32 — 589, 60% от 982")
        XCTAssertTrue(result.scrolls)
        XCTAssertEqual(result.listViewport, 543)
        XCTAssertEqual(result.tabHeight, 336, "вкладка занимает всё, что осталось рядом с длинным списком")
    }

    func testPanelStaysWithoutMusic() {
        let result = layout(groups(large: 1, compact: 2), player: false)
        XCTAssertEqual(result.width, 880)
        XCTAssertEqual(result.height, 356, "6 + (28 + 44 + 270) + 8")
    }

    func testWithoutSessionsThePanelIsAloneWithCollapseRow() {
        let result = layout([], player: true)
        XCTAssertFalse(result.hasList)
        XCTAssertEqual(result.width, 312)
        XCTAssertEqual(result.height, 525, "6 + (28 + 135 + 44 + 34 + 270) + 8")
        XCTAssertEqual(layout([], player: false).height, 390)
    }

    func testWithMusicClaudeLimitsStandUnderThePlayer() {
        let plain = layout(groups(large: 3, compact: 5))
        let limited = layout(groups(large: 3, compact: 5), usage: 2)
        XCTAssertTrue(limited.limitsInPanel)
        XCTAssertEqual(limited.listContent, plain.listContent, "над списком строки лимитов нет")
        XCTAssertEqual(limited.tabHeight, 267, "17 + 52 под лимиты, вкладке остаётся 543 − 276")
    }

    func testWithoutMusicClaudeLimitsAreOneRowOnTopOfTheList() {
        let plain = layout(groups(large: 3, compact: 5), player: false)
        let limited = layout(groups(large: 3, compact: 5), player: false, usage: 2)
        XCTAssertFalse(limited.limitsInPanel)
        XCTAssertEqual(limited.listContent - plain.listContent, 30)
    }

    func testWithoutSessionsAndMusicClaudeLimitsStackInThePanel() {
        let result = layout([], player: false, usage: 2)
        XCTAssertTrue(result.limitsInPanel)
        XCTAssertEqual(result.height - layout([], player: false).height, 52, "две строки по 22 и отступ 8")
    }

    func testOnASmallScreenTheTabShrinksSoTheIslandFitsSixtyPercent() {
        let result = layout(groups(large: 3, compact: 5), usage: 2, screen: 665)
        XCTAssertEqual(result.tabHeight, 77)
        XCTAssertEqual(result.height + 32, 399)
        XCTAssertEqual(layout([], player: true, usage: 2, screen: 665).height + 32, 399)
    }
}
