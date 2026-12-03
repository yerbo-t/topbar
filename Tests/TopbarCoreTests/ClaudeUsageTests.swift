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

    func testLevelGrowsAsTheLimitRunsOut() {
        func level(_ used: Double) -> ClaudeUsage.Level { ClaudeUsage.Window(used: used, resetsAt: 0).level }
        XCTAssertEqual([level(79.9), level(80), level(95)], [.normal, .high, .critical])
    }

    func testResetTodayShowsTimeAndLaterShowsWeekdayToo() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let locale = Locale(identifier: "ru_RU")
        // 1970-01-01 был четвергом: 10:00 и суббота 09:00.
        let today = ClaudeUsage.Window(used: 0, resetsAt: 36_000).resetText(now: 0, calendar: calendar, locale: locale)
        let later = ClaudeUsage.Window(used: 0, resetsAt: 2 * 86_400 + 32_400).resetText(now: 0, calendar: calendar, locale: locale)
        XCTAssertEqual(today, "до 10:00")
        XCTAssertEqual(later, "до сб 09:00")
    }
}
