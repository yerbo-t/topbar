import XCTest
@testable import TopbarCore

final class DockDragTests: XCTestCase {
    func testDraggedTileIsRecognised() {
        XCTAssertEqual(DockDrag.tileId(from: DockDrag.payload("app:com.apple.calculator")), "app:com.apple.calculator")
    }

    /// Перетащить на значок можно и чужой текст: он не должен двигать ряд.
    func testForeignTextIsNotATile() {
        XCTAssertNil(DockDrag.tileId(from: "app:com.apple.calculator"))
        XCTAssertNil(DockDrag.tileId(from: ""))
    }
}
