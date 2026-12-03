import CoreGraphics
import XCTest
@testable import TopbarCore

/// Значение «место значка» на macOS 27. Числа — из замера: знак на 1158, правее него раскладка, батарея, Wi-Fi, «Пункт
/// управления» и часы.
final class PusherSeatTests: XCTestCase {
    private func item(_ x: Double, _ w: Double) -> CGRect { CGRect(x: x, y: 0, width: w, height: 33) }

    func testSeedIsTheWidthOfEverythingRightOfTheGlyph() {
        let items = [item(1368, 123), item(1326, 26), item(1288, 22), item(1246, 26), item(1194, 44), item(1158, 36), item(1099, 40)]
        XCTAssertEqual(PusherSeat.seed(others: items, controlMinX: 1158), 241.25)
    }

    func testSeedGoesDownByTheGapWhenIconsEndedUpBetween() {
        XCTAssertEqual(PusherSeat.corrected(278, gap: 38, controlWidth: 36), 240)
    }

    func testSeedGoesUpWhenTheDividerEndedUpRightOfTheGlyph() {
        XCTAssertEqual(PusherSeat.corrected(200, gap: -60, controlWidth: 36), 236)
    }
}
