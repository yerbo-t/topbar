import XCTest
@testable import TopbarCore

final class IslandFigureTests: XCTestCase {
    private let ears = IslandFigure.Span(x: 560, width: 385)
    private let notch = IslandFigure.Span(x: 664, width: 185)
    private let panel = IslandFigure.Span(x: 316, width: 880)

    private func figure(openShare p: CGFloat, height: CGFloat = 274) -> IslandFigure {
        IslandFigure(rest: ears, neck: ears.mixed(with: notch, p), body: ears.mixed(with: panel, p), shoulder: 32, drop: height * p, radius: 11 + 17 * p)
    }

    private func assertBox(_ path: CGPath, _ expected: CGRect, line: UInt = #line) {
        let box = path.boundingBoxOfPath
        XCTAssertEqual(box.minX, expected.minX, accuracy: 0.001, line: line)
        XCTAssertEqual(box.minY, expected.minY, accuracy: 0.001, line: line)
        XCTAssertEqual(box.maxX, expected.maxX, accuracy: 0.001, line: line)
        XCTAssertEqual(box.maxY, expected.maxY, accuracy: 0.001, line: line)
    }

    func testCollapsedIslandFillsExactlyItsOwnFrame() {
        assertBox(figure(openShare: 0).path, CGRect(x: 560, y: 0, width: 385, height: 32))
    }

    func testOpenPanelReachesItsFullWidthAndJoinsTheNotch() {
        let path = figure(openShare: 1).path
        assertBox(path, CGRect(x: 316, y: 0, width: 880, height: 306))
        XCTAssertTrue(path.contains(CGPoint(x: 851, y: 31)), "вогнутый уголок у выреза закрашен")
        XCTAssertFalse(path.contains(CGPoint(x: 851, y: 10)), "выше уголка видна строка меню")
        XCTAssertFalse(path.contains(CGPoint(x: 900, y: 30)), "значки рядом с вырезом не закрыты")
    }

    func testClosingNeverGetsNarrowerThanTheCollapsedIsland() {
        var last = figure(openShare: 1).visible.body
        for step in stride(from: 1.0, through: 0, by: -0.002) {
            let body = figure(openShare: step).visible.body
            XCTAssertLessThanOrEqual(body.width, last.width + 0.001)
            XCTAssertLessThanOrEqual(body.x, ears.x + 0.001)
            XCTAssertGreaterThanOrEqual(body.maxX, ears.maxX - 0.001)
            last = body
        }
        XCTAssertEqual(last, ears)
    }

    func testOutlineHasNoJumpsOnTheWay() {
        var last = figure(openShare: 1).path.boundingBoxOfPath
        for step in stride(from: 1.0, through: 0, by: -0.002) {
            let box = figure(openShare: step).path.boundingBoxOfPath
            XCTAssertLessThan(abs(box.width - last.width), 8)
            XCTAssertLessThan(abs(box.height - last.height), 1)
            last = box
        }
    }

    func testSmallestListIsTallEnoughToSpreadFully() {
        let smallest = IslandListLayout.pad + IslandListLayout.headerHeight + IslandListLayout.compactRow + IslandListLayout.bottomPad
        let body = figure(openShare: 1, height: smallest).visible.body
        XCTAssertEqual(body, panel)
    }
}
