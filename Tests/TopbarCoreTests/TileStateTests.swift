import XCTest
@testable import TopbarCore

final class TileStateTests: XCTestCase {
    func testActionSurvivesTheTrip() {
        for action in [TileAction.selectProfile(id: "Ж\"1"), .openSession(id: "s"), .musicToggle, .configure] {
            XCTAssertEqual(TileAction(encoded: action.encoded), action)
        }
        XCTAssertNil(TileAction(encoded: "{\"rm\":{}}"))
    }

    func testIconShowsMostUrgentSessions() {
        var state = TileState()
        XCTAssertNil(state.urgent)
        state.sessions = [.init(id: "1", title: "a", state: .working, note: ""), .init(id: "2", title: "b", state: .waitingPermission, note: ""),
                          .init(id: "3", title: "c", state: .working, note: ""), .init(id: "4", title: "d", state: .waitingPermission, note: "")]
        XCTAssertEqual(state.urgent?.state, .waitingPermission)
        XCTAssertEqual(state.urgent?.count, 2)
    }
}
