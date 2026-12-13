import XCTest
@testable import TopbarCore

final class CommandOutputTests: XCTestCase {
    func testColoursAndEmptyEdgesAreDropped() {
        XCTAssertEqual(CommandOutput.lines("\n\n\u{1B}[32m42 ₸\u{1B}[0m  \n  остаток\n\n"), ["42 ₸", "  остаток"])
    }

    func testIconTakesFirstTwoFilledLinesAndCutsLongOnes() {
        let face = CommandOutput.face(["", "  up  ", "", "отвечает за 120 мс, всё хорошо"])
        XCTAssertEqual(face.main, "up")
        XCTAssertEqual(face.note, "отвечает за 120 мс…")
        XCTAssertEqual(CommandOutput.face(["123456789012345678"]).main, "1234567890123…")
        XCTAssertEqual(CommandOutput.face([]).main, "—")
        XCTAssertNil(CommandOutput.face(["один"]).note)
    }

    func testOutputIsCappedAtTheLineLimit() {
        let long = (1...50).map(String.init).joined(separator: "\n")
        XCTAssertEqual(CommandOutput.lines(long).count, CommandOutput.lineLimit)
        XCTAssertEqual(CommandOutput.lines(String(repeating: "x", count: 500)).first?.count, 200)
    }

    func testFailureSaysWhyInPlainWords() {
        XCTAssertNil(CommandOutput.failure(status: 0, isTimedOut: false, errors: "warning"))
        XCTAssertEqual(CommandOutput.failure(status: 7, isTimedOut: false, errors: "\ncurl: (7) Failed to connect\nmore"), "curl: (7) Failed to connect")
        XCTAssertEqual(CommandOutput.failure(status: 2, isTimedOut: false, errors: ""), "код выхода 2")
        XCTAssertEqual(CommandOutput.failure(status: 15, isTimedOut: true, errors: "x"), "дольше 20 с — остановлена")
    }

    func testCommandIsDueAfterItsIntervalWithSlackForTheMinuteClock() {
        let command = DockCommand(id: "c", name: "Сервер", command: "true", color: "#2f6fe4", interval: 60)
        XCTAssertTrue(command.isDue(lastRun: nil, now: 1000))
        XCTAssertFalse(command.isDue(lastRun: 1000, now: 1030))
        XCTAssertTrue(command.isDue(lastRun: 1000, now: 1050))
        var odd = command
        odd.interval = 7
        XCTAssertFalse(odd.isDue(lastRun: 1000, now: 1100))
        XCTAssertEqual(DockCommand.intervals.map(DockCommand.intervalName), ["1 мин", "5 мин", "15 мин", "1 ч"])
    }
}
