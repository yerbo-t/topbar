import Foundation

/// Событие календаря в том объёме, который показывает Dock.
public struct AgendaEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// Цвет календаря, «#rrggbb».
    public var color: String?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, color: String? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.color = color
    }
}

public struct AgendaDay: Equatable, Sendable, Identifiable {
    public var title: String
    public var events: [AgendaEvent]
    public var id: String { title }
}

/// Что из событий показывать на плитке и в окошке и какими словами.
public enum DockAgenda {
    /// Ещё не закончившиеся, по порядку начала.
    public static func upcoming(_ events: [AgendaEvent], now: Date) -> [AgendaEvent] {
        events.filter { $0.end > now }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Для плитки: идущее или ближайшее сегодня по времени, иначе сегодняшнее на весь день, иначе просто ближайшее.
    public static func next(_ events: [AgendaEvent], now: Date, calendar: Calendar) -> AgendaEvent? {
        let left = upcoming(events, now: now)
        let timed = left.first { !$0.isAllDay }
        if let timed, timed.start <= now || calendar.isDate(timed.start, inSameDayAs: now) { return timed }
        return left.first { $0.isAllDay && $0.start <= now } ?? timed ?? left.first
    }

    public static func when(_ event: AgendaEvent, now: Date, calendar: Calendar, locale: Locale) -> String {
        let day = dayWord(max(event.start, now), now: now, calendar: calendar, locale: locale)
        if event.isAllDay { return day.map { "\($0), весь день" } ?? "весь день" }
        if event.start <= now { return "идёт до \(time(event.end, calendar: calendar, locale: locale))" }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 60 { return "через \(minutes) мин" }
        let clock = "в \(time(event.start, calendar: calendar, locale: locale))"
        return day.map { "\($0) \(clock)" } ?? clock
    }

    /// Для значка: крупное и мелкое — коротко, в плашку шириной в пару слов.
    public static func badge(_ event: AgendaEvent, now: Date, calendar: Calendar, locale: Locale) -> (main: String, note: String) {
        let day = dayWord(max(event.start, now), now: now, calendar: calendar, locale: locale)
        if event.isAllDay { return (day ?? "сегодня", "весь день") }
        if event.start <= now { return ("идёт", "до \(time(event.end, calendar: calendar, locale: locale))") }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 60 { return ("\(minutes)", "мин") }
        return (time(event.start, calendar: calendar, locale: locale), day ?? "сегодня")
    }

    /// По дням для окошка; начавшееся раньше стоит в сегодняшнем дне.
    public static func days(_ events: [AgendaEvent], now: Date, calendar: Calendar, locale: Locale) -> [AgendaDay] {
        var days: [AgendaDay] = []
        var last: Date?
        for event in upcoming(events, now: now) {
            let day = calendar.startOfDay(for: max(event.start, now))
            if day == last {
                days[days.count - 1].events.append(event)
                continue
            }
            last = day
            let title = switch distance(to: day, from: now, calendar: calendar) {
            case 0: "Сегодня"
            case 1: "Завтра"
            default: format(day, "EEEdMMM", calendar: calendar, locale: locale)
            }
            days.append(AgendaDay(title: title, events: [event]))
        }
        return days
    }

    /// nil — сегодня, дальше «завтра» или короткий день недели.
    private static func dayWord(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String? {
        switch distance(to: date, from: now, calendar: calendar) {
        case 0: nil
        case 1: "завтра"
        default: format(date, "EEE", calendar: calendar, locale: locale).lowercased(with: locale)
        }
    }

    private static func distance(to date: Date, from now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    private static func time(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        format(date, "HHmm", calendar: calendar, locale: locale)
    }

    private static func format(_ date: Date, _ template: String, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
