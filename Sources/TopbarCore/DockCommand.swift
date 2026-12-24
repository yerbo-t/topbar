import Foundation

/// Свой виджет: значок в Dock и карточка на острове показывают ответ команды владельца.
public struct DockCommand: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Строка для `zsh -lc`. Значку не передаётся: он знает только номер виджета.
    public var command: String
    /// «#rrggbb» — один из цветов профилей.
    public var color: String
    /// Секунды между запусками, одно из `intervals`.
    public var interval: Int
    /// Виден на вкладке «Виджеты» острова, стоит он в Dock или нет.
    public var showsOnIsland: Bool

    public static let intervals = [60, 300, 900, 3600]
    public static let defaultInterval = 300

    public init(id: String, name: String, command: String, color: String, interval: Int = DockCommand.defaultInterval,
                showsOnIsland: Bool = false) {
        self.id = id
        self.name = name
        self.command = command
        self.color = color
        self.interval = interval
        self.showsOnIsland = showsOnIsland
    }

    /// Виджет, записанный до острова, на нём не виден.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        command = try values.decode(String.self, forKey: .command)
        color = try values.decode(String.self, forKey: .color)
        interval = try values.decode(Int.self, forKey: .interval)
        showsOnIsland = try values.decodeIfPresent(Bool.self, forKey: .showsOnIsland) ?? false
    }

    /// Пора запускать снова. Часы topbar проверяют раз в минуту с допуском, поэтому по умолчанию срок наступает чуть раньше полного
    /// интервала: иначе «раз в минуту» выходило бы раз в две. Кто проверяет часто, передаёт `slack` 0.
    public func isDue(lastRun: Double?, now: Double, slack: Double = 15) -> Bool {
        guard let lastRun else { return true }
        let interval = Double(Self.intervals.contains(self.interval) ? self.interval : Self.defaultInterval)
        return now - lastRun >= interval - slack
    }

    /// Подпись выбора «как часто».
    public static func intervalName(_ seconds: Int) -> String { seconds < 3600 ? "\(seconds / 60) мин" : "\(seconds / 3600) ч" }
}
