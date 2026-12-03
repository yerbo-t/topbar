import Foundation

/// Лимиты подписки Claude: окна пяти часов и недели. Источник — поле `rate_limits`, которое Claude Code передаёт строке статуса.
public struct ClaudeUsage: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// Израсходовано, 0…100.
        public var used: Double
        /// Когда окно обнулится, секунды от 1970.
        public var resetsAt: Double
        public init(used: Double, resetsAt: Double) {
            self.used = used
            self.resetsAt = resetsAt
        }
        /// Вниз: «100%» только когда лимит действительно кончился.
        public var percentText: String { "\(Int(used))%" }
        public var level: Level { used >= 95 ? .critical : used >= 80 ? .high : .normal }

        /// «до 14:20», а если не сегодня — «до сб 09:00».
        public func resetText(now: Double, calendar: Calendar = .current, locale: Locale = Locale(identifier: "ru_RU")) -> String {
            let reset = Date(timeIntervalSince1970: resetsAt)
            let format = DateFormatter()
            format.calendar = calendar
            format.timeZone = calendar.timeZone
            format.locale = locale
            format.dateFormat = calendar.isDate(reset, inSameDayAs: Date(timeIntervalSince1970: now)) ? "HH:mm" : "EE HH:mm"
            // Система пишет день недели с заглавной, а он тут в середине фразы.
            return "до " + format.string(from: reset).lowercased(with: locale)
        }
    }

    public enum Level: Equatable, Sendable { case normal, high, critical }

    public var fiveHour: Window?
    public var sevenDay: Window?

    public init(fiveHour: Window? = nil, sevenDay: Window? = nil) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
    }

    /// nil — лимитов во входе нет (оплата по ключу, или сессия ещё не получила первого ответа).
    public init?(statusInput data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else { return nil }
        func window(_ name: String) -> Window? {
            guard let value = limits[name] as? [String: Any],
                  let used = (value["used_percentage"] as? NSNumber)?.doubleValue,
                  let resetsAt = (value["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: used, resetsAt: resetsAt)
        }
        self.init(fiveHour: window("five_hour"), sevenDay: window("seven_day"))
        if fiveHour == nil, sevenDay == nil { return nil }
    }

    /// Сессии присылают то, что видели сами, и простаивающая повторяет старое: берётся окно, которое кончается позже,
    /// а в одном и том же — больший расход (внутри окна он только растёт).
    public func merged(with other: ClaudeUsage) -> ClaudeUsage {
        func newer(_ a: Window?, _ b: Window?) -> Window? {
            guard let a else { return b }
            guard let b else { return a }
            if a.resetsAt != b.resetsAt { return a.resetsAt > b.resetsAt ? a : b }
            return a.used >= b.used ? a : b
        }
        return ClaudeUsage(fiveHour: newer(fiveHour, other.fiveHour), sevenDay: newer(sevenDay, other.sevenDay))
    }

    /// Только ещё не обнулившиеся окна; nil — не осталось ни одного.
    public func current(now: Double) -> ClaudeUsage? {
        let alive = ClaudeUsage(fiveHour: fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
                                sevenDay: sevenDay.flatMap { $0.resetsAt > now ? $0 : nil })
        return alive.fiveHour == nil && alive.sevenDay == nil ? nil : alive
    }

    public static func load(from path: String) -> ClaudeUsage? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(ClaudeUsage.self, from: $0) }
    }

    /// Дописать увиденное к сохранённому. Молча: строка статуса не должна из-за этого пострадать.
    public static func store(_ usage: ClaudeUsage, at path: String) {
        let old = load(from: path)
        let new = old?.merged(with: usage) ?? usage
        guard new != old, let data = try? JSONEncoder().encode(new) else { return }
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
