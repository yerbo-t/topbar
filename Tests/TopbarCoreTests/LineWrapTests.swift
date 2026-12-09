import XCTest
@testable import TopbarCore

final class LineWrapTests: XCTestCase {
    /// Моноширинный шрифт: каждый знак шириной 1.
    private func rows(_ line: String, width: CGFloat) -> [String] {
        LineWrap.rows(line, width: width) { CGFloat($0.count) }
    }

    func testLineThatFitsStaysOneRow() {
        XCTAssertEqual(rows("git status", width: 20), ["git status"])
    }

    func testEmptyLineIsOneEmptyRow() {
        XCTAssertEqual(rows("", width: 20), [""])
    }

    func testLongLineBreaksAfterSpaces() {
        XCTAssertEqual(rows("echo one two three", width: 9), ["echo one ", "two three"])
    }

    func testSpaceAtTheBreakDoesNotPushTheWordDown() {
        // «echo one» занимает ровно 8: пробел после него не считается, слово остаётся на строке.
        XCTAssertEqual(rows("echo one two", width: 8), ["echo one ", "two"])
    }

    func testWordLongerThanRowIsCutByCharacters() {
        XCTAssertEqual(rows("abcdefghij", width: 4), ["abcd", "efgh", "ij"])
    }

    func testLongWordAfterShortOneStartsItsOwnRow() {
        XCTAssertEqual(rows("cat abcdefghij", width: 5), ["cat ", "abcde", "fghij"])
    }

    func testIndentStaysOnTheFirstRow() {
        XCTAssertEqual(rows("  стенда, снизу «Новое»", width: 12), ["  стенда, ", "снизу ", "«Новое»"])
    }

    func testRowsJoinedGiveTheLineBack() {
        let line = "new='''- метки в строке — два ровных ряда без переносов внутри ряда: сверху стадия и значок"
        XCTAssertEqual(rows(line, width: 17).joined(), line)
    }

    func testCharacterWiderThanRowStillMoves() {
        XCTAssertEqual(rows("abc", width: 0.5), ["a", "b", "c"])
    }
}
