import XCTest
@testable import TopbarCore

final class ClaudeUsageTests: XCTestCase {
    private func input(_ limits: String) -> Data { Data("{\"model\":{},\"rate_limits\":\(limits)}".utf8) }
    private func usage(five: (Double, Double)? = nil, week: (Double, Double)? = nil) -> ClaudeUsage {
        ClaudeUsage(fiveHour: five.map { .init(used: $0.0, resetsAt: $0.1) }, sevenDay: week.map { .init(used: $0.0, resetsAt: $0.1) })
    }

    func testReadsBothWindowsFromStatusLineInput() {
        let data = input(#"{"five_hour":{"used_percentage":23.5,"resets_at":1000},"seven_day":{"used_percentage":41,"resets_at":2000}}"#)
        XCTAssertEqual(ClaudeUsage(statusInput: data), usage(five: (23.5, 1000), week: (41, 2000)))
    }

    func testInputWithoutLimitsGivesNothing() {
        XCTAssertNil(ClaudeUsage(statusInput: Data(#"{"model":{}}"#.utf8)))
        XCTAssertNil(ClaudeUsage(statusInput: input("{}")))
        XCTAssertNil(ClaudeUsage(statusInput: Data("не json".utf8)))
    }

    /// Простаивающая сессия повторяет старые цифры: они не должны затирать свежие.
    func testWithinOneWindowTheHigherUseWins() {
        XCTAssertEqual(usage(five: (40, 1000)).merged(with: usage(five: (25, 1000))), usage(five: (40, 1000)))
        XCTAssertEqual(usage(five: (25, 1000)).merged(with: usage(five: (40, 1000))), usage(five: (40, 1000)))
    }

    func testLaterWindowReplacesTheEarlierOne() {
        XCTAssertEqual(usage(five: (90, 1000)).merged(with: usage(five: (2, 19000))), usage(five: (2, 19000)))
        XCTAssertEqual(usage(five: (2, 19000)).merged(with: usage(five: (90, 1000))), usage(five: (2, 19000)))
    }

    func testMergeKeepsAWindowTheOtherSideLacks() {
        XCTAssertEqual(usage(week: (10, 5000)).merged(with: usage(five: (5, 1000))), usage(five: (5, 1000), week: (10, 5000)))
    }

    func testExpiredWindowIsDropped() {
        XCTAssertEqual(usage(five: (90, 1000), week: (10, 5000)).current(now: 1000), usage(week: (10, 5000)))
        XCTAssertNil(usage(five: (90, 1000)).current(now: 1001))
    }

    func testStoredUsageMergesWithWhatIsOnDisk() throws {
        let path = Fx.tempDir().appendingPathComponent("sub/usage.json").path
        ClaudeUsage.store(usage(five: (40, 1000)), at: path)
        ClaudeUsage.store(usage(five: (25, 1000), week: (7, 9000)), at: path)
        XCTAssertEqual(ClaudeUsage.load(from: path), usage(five: (40, 1000), week: (7, 9000)))
    }

    func testPercentTextRoundsDownSoThatFullMeansFull() {
        XCTAssertEqual(ClaudeUsage.Window(used: 99.6, resetsAt: 0).percentText, "99%")
        XCTAssertEqual(ClaudeUsage.Window(used: 0.4, resetsAt: 0).percentText, "0%")
    }
}
