import Foundation

/// Что владелец включил из живых значков системного Dock.
public struct SystemDockTileSettings: Codable, Equatable, Sendable {
    public var isTimerOn = false
    public var groupIds: Set<String> = []
    public init() {}
}

/// То, что программа значка читает о себе из `config.json`.
public struct SystemDockTileConfig: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case timer, group, profile, claude, limits, music }
    public var kind: Kind
    public var name: String
    public var apps: [DockApp]
    public init(kind: Kind, name: String, apps: [DockApp] = []) { self.kind = kind; self.name = name; self.apps = apps }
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
        switch widget {
        case .profile: kind = .profile
        case .claude: kind = .claude
        case .limits: kind = .limits
        case .timer: kind = .timer
        case .music: kind = .music
        case .group(let group): (kind, apps) = (.group, group.apps)
        }
        self.init(id: widget.tileId, config: SystemDockTileConfig(kind: kind, name: widget.name, apps: apps))
    }

    public static let executableName = "topbar-tile"
    public static let configName = "config.json"
    /// Ключ Info.plist, по которому программа значка находит свои настройки.
    public static let configKey = "TopbarTileConfig"
    /// Ключ Info.plist с идентификатором topbar: кому значок передаёт просьбы.
    public static let mainKey = "TopbarMain"
    private static let timerId = "timer"
    private static let groupPrefix = "group-"

    public var appName: String { Self.fileName(config.name) + ".app" }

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

    /// Группы всех профилей, каждая один раз; первым берётся активный профиль.
    public static func groups(in book: DockProfiles) -> [DockGroup] {
        var seen: Set<String> = []
        return ([book.active] + book.profiles).flatMap(\.items).compactMap { item in
            guard case .group(let group) = item, seen.insert(group.id).inserted else { return nil }
            return group
        }
    }

    public static func id(forGroup groupId: String) -> String {
        groupPrefix + groupId.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined()
    }

    /// Какие значки сейчас должны работать. Пустой группе показывать нечего.
    public static func wanted(_ settings: SystemDockTileSettings, groups: [DockGroup]) -> [SystemDockTile] {
        var tiles: [SystemDockTile] = []
        if settings.isTimerOn { tiles.append(SystemDockTile(id: timerId, config: SystemDockTileConfig(kind: .timer, name: "Таймер"))) }
        for group in groups where settings.groupIds.contains(group.id) && !group.apps.isEmpty {
            tiles.append(SystemDockTile(id: id(forGroup: group.id), config: SystemDockTileConfig(kind: .group, name: group.name, apps: group.apps)))
        }
        return tiles
    }

    /// Папки значков, чьих групп больше нет: их пакеты можно удалить. Выключенные значки остаются — они могут быть закреплены в Dock.
    public static func orphans(_ ids: [String], groups: [DockGroup]) -> [String] {
        let alive = Set(groups.map { id(forGroup: $0.id) })
        return ids.filter { $0.hasPrefix(groupPrefix) && !alive.contains($0) }
    }

    /// Имя группы как имя файла: без «/» и «:», не скрытое и не пустое.
    static func fileName(_ name: String) -> String {
        var clean = name.map { "/:".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        return clean.isEmpty ? "Группа" : String(clean.prefix(60))
    }
}
