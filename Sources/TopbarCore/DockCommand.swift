import Foundation

/// Свой виджет Dock: значок показывает ответ команды владельца.
public struct DockCommand: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Строка для `zsh -lc`. Значку не передаётся: он знает только номер виджета.
    public var command: String
    /// «#rrggbb» — один из цветов профилей.
    public var color: String
    /// Секунды между запусками, одно из `intervals`.
    public var interval: Int

    public static let intervals = [60, 300, 900, 3600]
    public static let defaultInterval = 300

    public init(id: String, name: String, command: String, color: String, interval: Int = DockCommand.defaultInterval) {
        self.id = id
        self.name = name
        self.command = command
        self.color = color
        self.interval = interval
    }

    /// Пора запускать снова. Часы topbar проверяют раз в минуту с допуском, поэтому срок наступает чуть раньше полного интервала:
    /// иначе «раз в минуту» выходило бы раз в две.
    public func isDue(lastRun: Double?, now: Double) -> Bool {
        guard let lastRun else { return true }
        let interval = Double(Self.intervals.contains(self.interval) ? self.interval : Self.defaultInterval)
        return now - lastRun >= interval - 15
    }

    /// Подпись выбора «как часто».
    public static func intervalName(_ seconds: Int) -> String { seconds < 3600 ? "\(seconds / 60) мин" : "\(seconds / 3600) ч" }
}
