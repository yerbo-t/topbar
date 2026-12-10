import XCTest
@testable import TopbarCore

/// Экран 1512×982, координаты снизу вверх: свёрнутый остров стоит у верхнего края, панель списка висит под строкой меню.
final class IslandHoverTests: XCTestCase {
    private let strip = CGRect(x: 565, y: 950, width: 283, height: 32)
    private let list = CGRect(x: 316, y: 773, width: 880, height: 177)
    private let away = CGPoint(x: 300, y: 382)
    private let onEar = CGPoint(x: 600, y: 966)

    func testPointerComingToCollapsedIslandIsHover() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: away)
        XCTAssertNil(hover.sample(frames: [strip], pointer: away))
        XCTAssertEqual(hover.sample(frames: [strip], pointer: onEar), true)
        XCTAssertNil(hover.sample(frames: [strip], pointer: onEar))
    }

    func testIslandAppearingUnderRestingPointerIsNotHover() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: onEar)
        XCTAssertNil(hover.sample(frames: [strip], pointer: onEar))
        XCTAssertEqual(hover.sample(frames: [strip], pointer: away), false)
    }

    func testPointerOnNotchStaysInsideWhileListIsOpen() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: away)
        _ = hover.sample(frames: [strip], pointer: onEar)
        XCTAssertNil(hover.sample(frames: [strip, list], pointer: onEar))
        XCTAssertNil(hover.sample(frames: [strip, list], pointer: CGPoint(x: 900, y: 800)))
    }

    func testListCollapsedUnderPointerOnStripDoesNotHoverAgain() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: away)
        _ = hover.sample(frames: [strip], pointer: onEar)
        _ = hover.sample(frames: [strip, list], pointer: onEar)
        XCTAssertNil(hover.sample(frames: [strip], pointer: onEar))
        XCTAssertEqual(hover.sample(frames: [strip], pointer: away), false)
        XCTAssertEqual(hover.sample(frames: [strip], pointer: onEar), true)
    }

    func testListCollapsedFromPanelReportsLeaveThenHoverOnReturn() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: away)
        _ = hover.sample(frames: [strip], pointer: onEar)
        let onCollapseButton = CGPoint(x: 1150, y: 926)
        XCTAssertNil(hover.sample(frames: [strip, list], pointer: onCollapseButton))
        XCTAssertEqual(hover.sample(frames: [strip], pointer: onCollapseButton), false)
        XCTAssertEqual(hover.sample(frames: [strip], pointer: onEar), true)
    }

    func testPointerAtTopScreenEdgeIsOnIsland() {
        var hover = IslandHover()
        hover.appeared(frames: [strip], pointer: away)
        XCTAssertEqual(hover.sample(frames: [strip], pointer: CGPoint(x: 600, y: 982)), true)
    }
}
