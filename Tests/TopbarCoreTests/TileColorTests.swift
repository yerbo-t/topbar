import XCTest
@testable import TopbarCore

final class TileColorTests: XCTestCase {
    func testReadsHexAndRejectsGarbage() {
        XCTAssertEqual(TileColor(hex: "#ff8000"), TileColor(red: 1, green: 128.0 / 255, blue: 0))
        XCTAssertNil(TileColor(hex: "orange"))
    }

    func testBrightColorIsDarkenedUntilWhiteTextReads() {
        let yellow = TileColor(red: 1, green: 0.9, blue: 0.2)
        let backing = yellow.darkened()
        XCTAssertGreaterThanOrEqual(backing.contrastWithWhite, TileColor.readableContrast)
        // оттенок сохраняется: каналы уменьшены в одно число раз
        XCTAssertEqual(backing.green / backing.red, 0.9, accuracy: 0.001)
    }

    func testDarkColorIsLeftAsItIs() {
        let navy = TileColor(red: 0.05, green: 0.08, blue: 0.3)
        XCTAssertEqual(navy.darkened(), navy)
    }

    func testAccentPrefersColorfulPixelsOverGreyOnes() {
        let grey = TileColor(red: 0.5, green: 0.5, blue: 0.5), red = TileColor(red: 0.8, green: 0.1, blue: 0.1)
        let accent = TileColor.accent(of: [grey, grey, grey, red])
        XCTAssertEqual(accent?.red ?? 0, 0.8, accuracy: 0.001)
        XCTAssertEqual(accent?.green ?? 0, 0.1, accuracy: 0.001)
    }

    func testAccentOfGreyImageIsItsAverage() {
        let accent = TileColor.accent(of: [TileColor(red: 0.2, green: 0.2, blue: 0.2), TileColor(red: 0.4, green: 0.4, blue: 0.4)])
        XCTAssertEqual(accent?.red ?? 0, 0.3, accuracy: 0.001)
    }

    func testNoPixelsGiveNoAccent() {
        XCTAssertNil(TileColor.accent(of: []))
    }
}
