import XCTest
@testable import TopbarCore

final class DockAgendaTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let locale = Locale(identifier: "ru_RU")

    /// Декабрь 2026: 3-е — четверг.
    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, isAllDay: Bool = false) -> AgendaEvent {
        AgendaEvent(id: id, title: id, start: start, end: end, isAllDay: isAllDay)
    }

    private func when(_ event: AgendaEvent, now: Date) -> String {
        DockAgenda.when(event, now: now, calendar: calendar, locale: locale)
    }

    func testFinishedEventsAreDroppedAndTheRestGoByStart() {
        let events = [event("поздно", at(3, 18), at(3, 19)), event("прошло", at(3, 8), at(3, 9)), event("скоро", at(3, 11), at(3, 12))]
        XCTAssertEqual(DockAgenda.upcoming(events, now: at(3, 10)).map(\.id), ["скоро", "поздно"])
    }

    func testTileShowsTheTimedEventOfTodayBeforeAnAllDayOne() {
        let events = [event("отпуск", at(3), at(3, 23, 59), isAllDay: true), event("созвон", at(3, 15), at(3, 16))]
        XCTAssertEqual(DockAgenda.next(events, now: at(3, 10), calendar: calendar)?.id, "созвон")
    }

    func testTileShowsTodaysAllDayEventWhenTheNextTimedOneIsLater() {
        let events = [event("отпуск", at(3), at(3, 23, 59), isAllDay: true), event("созвон", at(4, 15), at(4, 16))]
        XCTAssertEqual(DockAgenda.next(events, now: at(3, 10), calendar: calendar)?.id, "отпуск")
    }

    func testTileIsEmptyWithoutEvents() {
        XCTAssertNil(DockAgenda.next([], now: at(3), calendar: calendar))
    }

    func testWhenSaysHowSoonAnEventWithinTheHourStarts() {
        XCTAssertEqual(when(event("a", at(3, 10, 37), at(3, 11)), now: at(3, 10)), "через 37 мин")
    }

    func testWhenSaysUntilWhenAnOngoingEventLasts() {
        XCTAssertEqual(when(event("a", at(3, 9), at(3, 15)), now: at(3, 10)), "идёт до 15:00")
    }

    func testWhenNamesTheTimeAndTheDay() {
        XCTAssertEqual(when(event("a", at(3, 18), at(3, 19)), now: at(3, 10)), "в 18:00")
        XCTAssertEqual(when(event("a", at(4, 9), at(4, 10)), now: at(3, 10)), "завтра в 09:00")
        XCTAssertEqual(when(event("a", at(7, 9), at(7, 10)), now: at(3, 10)), "пн в 09:00")
    }

    func testWhenForAllDayEvents() {
        XCTAssertEqual(when(event("a", at(3), at(3, 23, 59), isAllDay: true), now: at(3, 10)), "весь день")
        XCTAssertEqual(when(event("a", at(4), at(4, 23, 59), isAllDay: true), now: at(3, 10)), "завтра, весь день")
    }

    func testBadgeIsShortEnoughForTheIcon() {
        func badge(_ event: AgendaEvent, _ now: Date) -> [String] {
            let words = DockAgenda.badge(event, now: now, calendar: calendar, locale: locale)
            return [words.main, words.note]
        }
        XCTAssertEqual(badge(event("a", at(3, 10, 15), at(3, 11)), at(3, 10)), ["15", "мин"])
        XCTAssertEqual(badge(event("a", at(3, 9), at(3, 11, 30)), at(3, 10)), ["идёт", "до 11:30"])
        XCTAssertEqual(badge(event("a", at(3, 18), at(3, 19)), at(3, 10)), ["18:00", "сегодня"])
        XCTAssertEqual(badge(event("a", at(4, 9, 5), at(4, 10)), at(3, 10)), ["09:05", "завтра"])
        XCTAssertEqual(badge(event("a", at(3), at(3, 23, 59), isAllDay: true), at(3, 10)), ["сегодня", "весь день"])
    }

    func testDaysGroupEventsAndPutAMultiDayOneUnderToday() {
        let events = [event("поездка", at(2), at(5, 23, 59), isAllDay: true), event("созвон", at(4, 15), at(4, 16)), event("врач", at(7, 9), at(7, 10))]
        let days = DockAgenda.days(events, now: at(3, 10), calendar: calendar, locale: locale)
        XCTAssertEqual(days.map(\.events).map { $0.map(\.id) }, [["поездка"], ["созвон"], ["врач"]])
        XCTAssertEqual(days.prefix(2).map(\.title), ["Сегодня", "Завтра"])
        XCTAssertTrue(days[2].title.contains("7"))
    }
}
