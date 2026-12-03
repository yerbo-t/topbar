import XCTest
@testable import TopbarCore

final class DockSizingTests: XCTestCase {
    func testKeepsPreferredSizeWhenRowFits() {
        XCTAssertEqual(DockSizing.iconSize(preferred: 52, units: 10, fixed: 80, available: 1500), 52)
    }

    func testShrinksToFitScreen() {
        // 25 значков при 128 пт в 1512 пт не влезают
        XCTAssertEqual(DockSizing.iconSize(preferred: 96, units: 25, fixed: 180, available: 1496), 52)
    }

    func testNeverGoesBelowSmallest() {
        XCTAssertEqual(DockSizing.iconSize(preferred: 52, units: 100, fixed: 0, available: 800), DockSizing.smallest)
    }
}
