import Foundation

/// Таймер в системном Dock, включённый до профилей (0.3.x).
public struct SystemDockTileSettings: Codable, Equatable, Sendable {
    public var isTimerOn = false
    public init() {}
}

/// То, что программа значка читает о себе из `config.json`.
public struct SystemDockTileConfig: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case timer, group, profile, claude, limits, music, events, weather, command }
    public var kind: Kind
    public var name: String
    public var apps: [DockApp]
    /// Своего виджета: его цвет и номер, по которому topbar находит ответ команды. Самой команды здесь нет:
    /// от этих настроек зависит пересборка пакета, а команду правят чаще.
    public var color: String?
    public var commandId: String?
    public init(kind: Kind, name: String, apps: [DockApp] = [], color: String? = nil, commandId: String? = nil) {
        self.kind = kind
        self.name = name
        self.apps = apps
        self.color = color
        self.commandId = commandId
    }
}

/// Один живой значок: своя папка, свой пакет, свой идентификатор.
public struct SystemDockTile: Equatable, Sendable {
    /// «timer» или «group-<id>»: имя папки значка и хвост идентификатора пакета.
    public var id: String
    public var config: SystemDockTileConfig
    public init(id: String, config: SystemDockTileConfig) { self.id = id; self.config = config }

    public init(_ widget: DockWidget) {
        let kind: SystemDockTileConfig.Kind
        var apps: [DockApp] = []
        var color: String?, commandId: String?
        switch widget {
        case .profile: kind = .profile
        case .claude: kind = .claude
        case .limits: kind = .limits
        case .timer: kind = .timer
        case .music: kind = .music
        case .events: kind = .events
        case .weather: kind = .weather
        case .group(let group): (kind, apps) = (.group, group.apps)
        case .command(let command): (kind, color, commandId) = (.command, command.color, command.id)
        }
        self.init(id: widget.tileId, config: SystemDockTileConfig(kind: kind, name: widget.name, apps: apps, color: color, commandId: commandId))
    }

    public static let executableName = "topbar-tile"
    public static let configName = "config.json"
    /// Ключ Info.plist, по которому программа значка находит свои настройки.
    public static let configKey = "TopbarTileConfig"
    /// Ключ Info.plist с идентификатором topbar: кому значок передаёт просьбы.
    public static let mainKey = "TopbarMain"
    private static let groupPrefix = "group-"
    private static let commandPrefix = "command-"

    public var appName: String { Self.fileName(config.name, fallback: config.kind == .command ? "Свой виджет" : "Группа") + ".app" }

    /// Отметка собранного пакета: другая — значит пересобрать (сменились настройки или сама программа значка).
    public func stamp(program: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let settings = (try? encoder.encode(config)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return program + "\n" + settings
    }

    public func bundleIdentifier(main: String) -> String { Self.bundleIdentifier(main: main, id: id) }
    public static func bundleIdentifier(main: String, id: String) -> String { identifierPrefix(main: main) + id }
    public static func identifierPrefix(main: String) -> String { main + ".tile." }

    /// Объявление «перерисуйтесь»: Dock перезапущен.
    public static func redraw(main: String) -> String { identifierPrefix(main: main) + "redraw" }

    public func infoPlist(main: String, configPath: String) -> [String: Any] {
        ["CFBundleExecutable": Self.executableName,
         "CFBundleIdentifier": bundleIdentifier(main: main),
         "CFBundleName": config.name,
         "CFBundlePackageType": "APPL",
         "CFBundleShortVersionString": "1",
         "CFBundleVersion": "1",
         "CFBundleIconFile": "icon",
         "LSMinimumSystemVersion": "14.0",
         "NSHighResolutionCapable": true,
         Self.mainKey: main,
         Self.configKey: configPath]
    }

    public static func id(forGroup groupId: String) -> String { groupPrefix + safe(groupId) }
    public static func id(forCommand commandId: String) -> String { commandPrefix + safe(commandId) }

    private static func safe(_ id: String) -> String { id.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined() }

    /// Папки значков, чьих групп и своих виджетов больше нет: их пакеты можно удалить. Выключенные значки остаются — они могут быть закреплены в Dock.
    public static func orphans(_ ids: [String], groups: [DockGroup], commands: [DockCommand] = []) -> [String] {
        let alive = Set(groups.map { id(forGroup: $0.id) } + commands.map { id(forCommand: $0.id) })
        return ids.filter { ($0.hasPrefix(groupPrefix) || $0.hasPrefix(commandPrefix)) && !alive.contains($0) }
    }

    /// Название как имя файла: без «/» и «:», не скрытое и не пустое.
    static func fileName(_ name: String, fallback: String = "Группа") -> String {
        var clean = name.map { "/:".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        return clean.isEmpty ? fallback : String(clean.prefix(60))
    }
}
