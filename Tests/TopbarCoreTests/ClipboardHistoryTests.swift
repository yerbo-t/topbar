import XCTest
@testable import TopbarCore

final class ClipboardHistoryTests: XCTestCase {
    private func history(_ texts: [String]) -> ClipboardHistory {
        var result = ClipboardHistory()
        for (i, text) in texts.enumerated() { result.add(text, time: Double(i)) }
        return result
    }

    func testNewestIsFirstAndRepeatMovesUp() {
        XCTAssertEqual(history(["a", "b", "a"]).items.map(\.text), ["a", "b"])
    }

    func testKeepsOnlyTwenty() {
        let items = history((1...25).map(String.init)).items
        XCTAssertEqual(items.count, 20)
        XCTAssertEqual(items.first?.text, "25")
        XCTAssertEqual(items.last?.text, "6")
    }

    func testBlankAndHugeTextsAreSkipped() {
        XCTAssertTrue(history([" \n ", String(repeating: "x", count: ClipboardHistory.maxLength + 1)]).items.isEmpty)
    }

    func testPasswordManagerMarkIsSecret() {
        XCTAssertTrue(ClipboardHistory.isSecret(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(ClipboardHistory.isSecret(types: ["public.utf8-plain-text"]))
    }

    func testClearForgetsEverything() {
        var result = history(["a"])
        result.clear()
        XCTAssertTrue(result.items.isEmpty)
    }

    func testPreviewIsFirstNonEmptyLine() {
        XCTAssertEqual(ClipboardHistory.preview("\n   \n  привет  \nмир"), "привет")
    }

    func testAgeText() {
        XCTAssertEqual(ClipboardHistory.ageText(100, now: 130), "сейчас")
        XCTAssertEqual(ClipboardHistory.ageText(100, now: 100 + 125), "2 мин")
        XCTAssertEqual(ClipboardHistory.ageText(100, now: 100 + 7300), "2 ч")
    }

    func testWithoutSlackCommandWaitsForItsFullInterval() {
        let command = DockCommand(id: "1", name: "n", command: "c", color: "#000000", interval: 60)
        XCTAssertFalse(command.isDue(lastRun: 0, now: 50, slack: 0))
        XCTAssertTrue(command.isDue(lastRun: 0, now: 60, slack: 0))
        XCTAssertTrue(command.isDue(lastRun: 0, now: 50))
    }

    func testCommandSavedBeforeIslandIsNotShownThere() throws {
        let old = ##"{"id":"1","name":"n","command":"c","color":"#000000","interval":300}"##
        XCTAssertFalse(try JSONDecoder().decode(DockCommand.self, from: Data(old.utf8)).showsOnIsland)
        let new = DockCommand(id: "1", name: "n", command: "c", color: "#000000", showsOnIsland: true)
        XCTAssertTrue(try JSONDecoder().decode(DockCommand.self, from: JSONEncoder().encode(new)).showsOnIsland)
    }
}
