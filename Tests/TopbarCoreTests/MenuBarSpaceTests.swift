import CoreGraphics
import XCTest
@testable import TopbarCore

/// Свободное место справа от выреза по рамкам из строки меню macOS 27. Числа — из замера на экране 1512 с вырезом.
final class MenuBarSpaceTests: XCTestCase {
    private func item(_ x: Double, _ w: Double) -> CGRect { CGRect(x: x, y: 0, width: w, height: 33) }

    func testSpaceRunsFromTheNotchToTheLeftmostItem() {
        let items = [item(1368, 123), item(1158, 36), item(1194, 44)]
        XCTAssertEqual(MenuBarSpace.freeRightOfNotch(items: items, overflowButton: nil, notchRight: 848), 310)
    }

    func testItemsFoldedIntoTheOverflowAreNotOnTheBar() {
        // непоместившиеся система складывает стопкой на «: видна только сама «
        let items = [item(847, 47), item(856, 38), item(910, 22)]
        XCTAssertEqual(MenuBarSpace.freeRightOfNotch(items: items, overflowButton: item(877, 18), notchRight: 848), 29)
    }

    func testItemsUnderTheNotchDoNotCount() {
        XCTAssertEqual(MenuBarSpace.freeRightOfNotch(items: [item(700, 40), item(1000, 30)], overflowButton: nil, notchRight: 848), 152)
    }

    func testNothingRightOfTheNotchIsUnknown() {
        XCTAssertNil(MenuBarSpace.freeRightOfNotch(items: [], overflowButton: nil, notchRight: 848))
    }
}
