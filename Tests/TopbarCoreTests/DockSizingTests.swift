import XCTest
@testable import TopbarCore

final class DockSizingTests: XCTestCase {
    func testSpacersAndMusicTakeTheirShareAndSeparatorsAreFixed() {
        let tiles = [DockTile(.item(.spacer(id: "s"))), DockTile(.item(.music)), DockTile(.separator("end")), DockTile(.trash)]
        let row = DockSizing.measure(tiles, spacing: 6)
        XCTAssertEqual(row.units, 0.5 + DockSizing.musicUnits + 1)
        XCTAssertEqual(row.fixed, DockSizing.separatorWidth + 3 * 6 + 2 * DockSizing.padding)
    }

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

    func testNarrowMusicTakesOneIcon() {
        XCTAssertEqual(DockSizing.measure([DockTile(.item(.music))], spacing: 0, isMusicNarrow: true).units, 1)
    }

    func testEventsTileIsWide() {
        XCTAssertEqual(DockSizing.measure([DockTile(.item(.events))], spacing: 0).units, DockSizing.eventsUnits)
    }

    func testWeatherTileTakesTwoIcons() {
        XCTAssertEqual(DockSizing.measure([DockTile(.item(.weather))], spacing: 0).units, DockSizing.weatherUnits)
    }

    func testDateTakesOneIconAndTimerIsWider() {
        let tiles = [DockTile(.item(.date)), DockTile(.item(.timer))]
        XCTAssertEqual(DockSizing.measure(tiles, spacing: 0).units, 1 + DockSizing.timerUnits)
    }
}
