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

    private func layout(_ groups: [ProjectGroup], player: Bool = true, pins: Int = 6, message: CGFloat = 0, usage: Int = 0) -> IslandListLayout {
        IslandListLayout.make(groups: groups, hasPlayer: player, pinCount: pins, messageHeight: message, usageMeters: usage,
                              notchHeight: 32, screenHeight: 982)
    }

    func testFullIslandIs880Wide() {
        // 3 крупные + 3 однострочные в шести проектах: 36 + 162 + 108 + 5 × 4 = 326; панель 28 + 135 + 29 + 160 = 352 выше.
        let result = layout(groups(large: 3, compact: 3))
        XCTAssertEqual(result.width, 880)
        XCTAssertEqual(result.height, 366)
        XCTAssertFalse(result.scrolls)
    }

    func testListTallerThanPanelSetsHeight() {
        // 3 крупные + 5 однострочных в восьми проектах: 36 + 162 + 180 + 7 × 4 = 406.
        XCTAssertEqual(layout(groups(large: 3, compact: 5)).height, 420)
    }

    func testSessionsOfOneProjectHaveNoGapBetweenThem() {
        // Те же восемь строк в четырёх проектах: промежутков три, а не семь.
        XCTAssertEqual(layout(groups(large: 3, compact: 5, perProject: 2)).listContent, 390)
    }

    func testWithoutPlayerAndPinsThereIsNoSidePanel() {
        let result = layout(groups(large: 1, compact: 2), player: false, pins: 0)
        XCTAssertFalse(result.hasSide)
        XCTAssertEqual(result.width, 572)
        XCTAssertEqual(result.height, 184, "6 + (36 + 54 + 72 + 2 × 4) + 8")
    }

    func testManySessionsStopAtSixtyPercentOfScreenAndScroll() {
        let result = layout(groups(large: 0, compact: 20))
        XCTAssertEqual(result.height, 557, "вместе с вырезом 32 — 589, 60% от 982")
        XCTAssertTrue(result.scrolls)
        XCTAssertEqual(result.listViewport, 543)
    }

    func testMusicWithoutSessionsIsPanelAloneWithCollapseRow() {
        let result = layout([], player: true, pins: 0)
        XCTAssertFalse(result.hasList)
        XCTAssertEqual(result.width, 312)
        XCTAssertEqual(result.height, 211, "6 + (28 + 135 + 34) + 8")
    }

    func testWithNothingToListThePanelStaysForItsButtons() {
        let result = layout([], player: false, pins: 0)
        XCTAssertTrue(result.hasSide, "остров без сессий и музыки держит режим «не спать»: выключить его больше негде")
        XCTAssertEqual(result.width, 312)
        XCTAssertEqual(result.height, 76, "6 + (28 + 34) + 8")
    }

    func testPinMessageAddsItsHeightUnderTiles() {
        let plain = layout(groups(large: 0, compact: 1), player: false, pins: 4)
        let noted = layout(groups(large: 0, compact: 1), player: false, pins: 4, message: 30)
        XCTAssertEqual(plain.height, 156, "6 + (28 + 20 + 8 + 86) + 8; два ряда плиток: 40 + 6 + 40")
        XCTAssertEqual(noted.height - plain.height, 38)
    }

    func testClaudeLimitsAreOneRowOnTopOfTheList() {
        let plain = layout(groups(large: 3, compact: 5))
        let limited = layout(groups(large: 3, compact: 5), usage: 2)
        XCTAssertEqual(limited.listContent - plain.listContent, 30)
        XCTAssertEqual(limited.height - plain.height, 30)
    }

    func testWithoutSessionsClaudeLimitsStackInThePanel() {
        let plain = layout([], player: true, pins: 0)
        XCTAssertEqual(layout([], player: true, pins: 0, usage: 2).height - plain.height, 52, "две строки по 22 и отступ 8")
        XCTAssertEqual(layout([], player: true, pins: 0, usage: 1).height - plain.height, 30)
    }

    func testOddPinCountTakesAnExtraRow() {
        XCTAssertEqual(layout([], player: false, pins: 5).height - layout([], player: false, pins: 4).height, 46)
    }
}
