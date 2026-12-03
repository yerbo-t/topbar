import XCTest
@testable import TopbarCore

final class DockTimerTests: XCTestCase {
    private func running(_ seconds: Double = 60) -> DockTimer {
        var timer = DockTimer()
        timer.start(seconds: seconds, now: 1000)
        return timer
    }

    func testStartedTimerCountsDown() {
        XCTAssertEqual(running().remaining(now: 1015), 45)
        XCTAssertEqual(running().progress(now: 1015), 0.25)
    }

    func testPausedTimerKeepsWhatIsLeft() {
        var timer = running()
        timer.pause(now: 1020)
        XCTAssertEqual(timer.remaining(now: 5000), 40)
    }

    func testResumedTimerContinuesFromWhatWasLeft() {
        var timer = running()
        timer.pause(now: 1020)
        timer.resume(now: 2000)
        XCTAssertEqual(timer.state, .running(end: 2040))
    }

    func testTickReportsTheEndOnlyOnce() {
        var timer = running()
        XCTAssertFalse(timer.tick(now: 1059))
        XCTAssertTrue(timer.tick(now: 1061))
        XCTAssertFalse(timer.tick(now: 1062))
        XCTAssertEqual(timer.state, .finished)
        XCTAssertEqual(timer.remaining(now: 1062), 0)
    }

    func testResetReturnsToIdle() {
        var timer = running()
        timer.reset()
        XCTAssertEqual(timer, DockTimer())
    }

    func testPauseAndResumeDoNothingWhenIdle() {
        var timer = DockTimer()
        timer.pause(now: 1)
        timer.resume(now: 2)
        XCTAssertEqual(timer.state, .idle)
    }

    func testTextShowsMinutesAndSecondsAndHoursWhenNeeded() {
        XCTAssertEqual(DockTimer.text(300), "05:00")
        XCTAssertEqual(DockTimer.text(59.2), "01:00")
        XCTAssertEqual(DockTimer.text(3725), "1:02:05")
        XCTAssertEqual(DockTimer.text(0), "00:00")
    }
}
