import XCTest
@testable import TopbarCore

final class TileStateTests: XCTestCase {
    func testActionSurvivesTheTrip() {
        for action in [TileAction.selectProfile(id: "Ж\"1"), .openSession(id: "s"), .musicToggle, .configure, .runCommand(id: "c"), .chooseCity, .editCommand(id: "c")] {
            XCTAssertEqual(TileAction(encoded: action.encoded), action)
        }
        XCTAssertNil(TileAction(encoded: "{\"rm\":{}}"))
    }

    func testStateWithoutCalendarAndWeatherStillReads() throws {
        let old = #"{"profiles":[],"activeProfileId":"","sessions":[]}"#
        let state = try JSONDecoder().decode(TileState.self, from: Data(old.utf8))
        XCTAssertNil(state.agenda)
        XCTAssertNil(state.weather)
    }

    func testCalendarAndWeatherSurviveTheTrip() throws {
        var state = TileState()
        state.agenda = .init(access: .granted, events: [AgendaEvent(id: "1", title: "Созвон", start: Date(timeIntervalSince1970: 60), end: Date(timeIntervalSince1970: 120), color: "#ff0000")])
        state.weather = .init(city: "Алматы", report: nil, isFailing: true)
        XCTAssertEqual(try JSONDecoder().decode(TileState.self, from: JSONEncoder().encode(state)), state)
        XCTAssertEqual(TileAction(encoded: TileAction.askCalendar.encoded), .askCalendar)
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
