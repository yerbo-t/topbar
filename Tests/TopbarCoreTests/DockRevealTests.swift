import XCTest
@testable import TopbarCore

final class DockRevealTests: XCTestCase {
    private func shown() -> DockReveal {
        var reveal = DockReveal()
        _ = reveal.update(atEdge: true, overDock: false, isHeld: false, now: 0)
        _ = reveal.update(atEdge: true, overDock: false, isHeld: false, now: 1)
        return reveal
    }

    func testShowsOnlyAfterMouseStaysAtEdge() {
        var reveal = DockReveal()
        XCTAssertFalse(reveal.update(atEdge: true, overDock: false, isHeld: false, now: 10))
        XCTAssertEqual(reveal.deadline, 10 + DockReveal.showDelay)
        XCTAssertTrue(reveal.update(atEdge: true, overDock: false, isHeld: false, now: 10.2))
        XCTAssertTrue(reveal.isShown)
    }

    func testPassingByTheEdgeDoesNotShow() {
        var reveal = DockReveal()
        _ = reveal.update(atEdge: true, overDock: false, isHeld: false, now: 0)
        _ = reveal.update(atEdge: false, overDock: false, isHeld: false, now: 0.05)
        XCTAssertFalse(reveal.update(atEdge: true, overDock: false, isHeld: false, now: 0.2))
    }

    func testHidesAfterMouseLeaves() {
        var reveal = shown()
        XCTAssertFalse(reveal.update(atEdge: false, overDock: false, isHeld: false, now: 2))
        XCTAssertTrue(reveal.update(atEdge: false, overDock: false, isHeld: false, now: 2.4))
        XCTAssertFalse(reveal.isShown)
    }

    func testStaysWhileMouseIsOverDockOrMenuIsOpen() {
        var reveal = shown()
        XCTAssertFalse(reveal.update(atEdge: false, overDock: true, isHeld: false, now: 5))
        XCTAssertFalse(reveal.update(atEdge: false, overDock: false, isHeld: true, now: 9))
        XCTAssertNil(reveal.deadline)
        XCTAssertTrue(reveal.isShown)
    }
}
