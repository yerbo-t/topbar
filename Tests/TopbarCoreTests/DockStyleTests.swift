import XCTest
@testable import TopbarCore

final class DockStyleTests: XCTestCase {
    private func decode(_ json: String) throws -> DockStyle { try JSONDecoder().decode(DockStyle.self, from: Data(json.utf8)) }

    func testMissingValuesTakeDefaults() throws {
        XCTAssertEqual(try decode("{}"), DockStyle())
    }

    func testOutOfRangeAndBrokenValuesAreCorrected() throws {
        let style = try decode(#"{"iconSize": 900, "spacing": -3, "tint": "красный", "opacity": "x", "isAlwaysVisible": true}"#)
        XCTAssertEqual(style.iconSize, 96)
        XCTAssertEqual(style.spacing, 0)
        XCTAssertEqual(style.tint, DockStyle().tint)
        XCTAssertEqual(style.opacity, DockStyle().opacity)
        XCTAssertTrue(style.isAlwaysVisible)
    }

    func testReadsColorComponents() {
        let rgb = DockStyle.rgb("#ff0080")
        XCTAssertEqual(rgb?.red, 1)
        XCTAssertEqual(rgb?.green, 0)
        XCTAssertEqual(rgb?.blue ?? 0, 128.0 / 255, accuracy: 0.0001)
        XCTAssertNil(DockStyle.rgb("#12"))
    }

    func testStyleSavedBeforeGlassGetsGlass() throws {
        let style = try JSONDecoder().decode(DockStyle.self, from: Data(#"{"iconSize":40}"#.utf8))
        XCTAssertTrue(style.isGlass)
    }

    func testTurnedOffGlassStaysOff() throws {
        var style = DockStyle()
        style.isGlass = false
        XCTAssertFalse(try JSONDecoder().decode(DockStyle.self, from: JSONEncoder().encode(style)).isGlass)
    }

    func testMusicIsWideUnlessChosenNarrow() throws {
        XCTAssertFalse(try JSONDecoder().decode(DockStyle.self, from: Data("{}".utf8)).isMusicNarrow)
        XCTAssertTrue(try JSONDecoder().decode(DockStyle.self, from: Data(#"{"isMusicNarrow":true}"#.utf8)).isMusicNarrow)
    }
}
