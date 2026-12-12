import Foundation

/// Виджет, который topbar ставит в системный Dock.
public enum DockWidget: Codable, Equatable, Sendable {
    case profile, claude, limits, timer, music, events, weather
    case group(DockGroup)
    case command(DockCommand)

    /// Виджеты, которых в ряду бывает по одному. Кого здесь нет, того чтение ряда пропускает.
    public static let single: [DockWidget] = [.profile, .claude, .limits, .timer, .music, .events, .weather]

    /// Имя папки значка и хвост идентификатора пакета.
    public var tileId: String {
        switch self {
        case .profile: "profile"
        case .claude: "claude"
        case .limits: "limits"
        case .timer: "timer"
        case .music: "music"
        case .events: "events"
        case .weather: "weather"
        case .group(let group): SystemDockTile.id(forGroup: group.id)
        case .command(let command): SystemDockTile.id(forCommand: command.id)
        }
    }

    /// Подпись под значком в Dock.
    public var name: String {
        switch self {
        case .profile: "Профиль"
        case .claude: "Сессии Claude"
        case .limits: "Лимиты Claude"
        case .timer: "Таймер"
        case .music: "Музыка"
        case .events: "Событие"
        case .weather: "Погода"
        case .group(let group): group.name
        case .command(let command): command.name
        }
    }
}

/// Одно место в ряду системного Dock.
public struct DockEntry: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: Codable, Equatable, Sendable {
        case app(DockApp)
        case folder(path: String)
        case spacer
        case widget(DockWidget)
        /// Что topbar не разбирает (файл, ссылка): хранится и возвращается как есть.
        case other(name: String)
    }

    public var id: String
    public var kind: Kind
    /// Справа от черты: папки и файлы.
    public var isRight: Bool
    /// Запись Dock целиком: в ней закладка файла и вид папки, которые заново не собрать.
    var raw: Data?

    init(id: String, kind: Kind, isRight: Bool, raw: Data? = nil) {
        self.id = id
        self.kind = kind
        self.isRight = isRight
        self.raw = raw
    }

    public static func app(_ app: DockApp) -> DockEntry { DockEntry(id: "app:\(app.bundleId)", kind: .app(app), isRight: false) }
    public static func folder(_ path: String) -> DockEntry { DockEntry(id: "folder:\(path)", kind: .folder(path: path), isRight: true) }
    public static func widget(_ widget: DockWidget) -> DockEntry { DockEntry(id: "widget:\(widget.tileId)", kind: .widget(widget), isRight: false) }
    /// `number` уходит в запись Dock: по нему промежуток узнаётся при чтении.
    public static func spacer(number: UInt32) -> DockEntry { DockEntry(id: "spacer:\(number)", kind: .spacer, isRight: false) }

    public var name: String {
        switch kind {
        case .app(let app): app.name
        case .folder(let path): (path as NSString).lastPathComponent
        case .spacer: "Промежуток"
        case .widget(let widget): widget.name
        case .other(let name): name
        }
    }

    public var widget: DockWidget? { if case .widget(let widget) = kind { widget } else { nil } }
}

/// Ряд системного Dock в том виде, в каком он лежит в настройках `com.apple.dock`, и обратно.
public struct SystemDockRow {
    public static let appsKey = "persistent-apps"
    public static let foldersKey = "persistent-others"
    public static let recentsKey = "recent-apps"
    public static let sizeKey = "tilesize"

    /// Идентификатор самого topbar: по нему в ряду узнаются свои виджеты.
    private let main: String
    /// Папка с пакетами виджетов.
    private let tilesPath: String

    public init(main: String, tilesPath: String) {
        self.main = main
        self.tilesPath = tilesPath
    }

    /// `known` — группы всех профилей и свои виджеты: в Dock лежит только номер. Незнакомый номер пропускается, такого уже нет.
    public func read(_ prefs: [String: Any], known groups: [DockGroup], commands: [DockCommand] = []) -> [DockEntry] {
        var entries: [DockEntry] = []
        for (key, isRight) in [(Self.appsKey, false), (Self.foldersKey, true)] {
            for (index, tile) in (prefs[key] as? [[String: Any]] ?? []).enumerated() {
                guard let entry = entry(tile, index: index, isRight: isRight, groups: groups, commands: commands),
                      !entries.contains(where: { $0.id == entry.id }) else { continue }
                entries.append(entry)
            }
        }
        return entries
    }

    private func entry(_ tile: [String: Any], index: Int, isRight: Bool, groups: [DockGroup], commands: [DockCommand]) -> DockEntry? {
        let data = tile["tile-data"] as? [String: Any] ?? [:]
        let type = tile["tile-type"] as? String ?? ""
        let raw = try? PropertyListSerialization.data(fromPropertyList: tile, format: .binary, options: 0)
        let number = (tile["GUID"] as? NSNumber)?.stringValue ?? "\(isRight ? "right" : "left")-\(index)"
        if type.hasSuffix("spacer-tile") { return DockEntry(id: "spacer:\(number)", kind: .spacer, isRight: isRight, raw: raw) }
        let path = Self.path(in: data)
        let name = data["file-label"] as? String ?? path.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? ""
        if let bundleId = data["bundle-identifier"] as? String ?? path.flatMap(bundleId(ofTileAt:)), let path {
            let prefix = SystemDockTile.identifierPrefix(main: main)
            if bundleId.hasPrefix(prefix) {
                let tileId = String(bundleId.dropFirst(prefix.count))
                let widget = DockWidget.single.first { $0.tileId == tileId }
                    ?? groups.first { SystemDockTile.id(forGroup: $0.id) == tileId }.map(DockWidget.group)
                    ?? commands.first { SystemDockTile.id(forCommand: $0.id) == tileId }.map(DockWidget.command)
                return widget.map(DockEntry.widget)
            }
            if !isRight { return DockEntry(id: "app:\(bundleId)", kind: .app(DockApp(bundleId: bundleId, path: path, name: name)), isRight: false, raw: raw) }
        }
        if type == "directory-tile", let path { return DockEntry(id: "folder:\(path)", kind: .folder(path: path), isRight: isRight, raw: raw) }
        guard raw != nil, !type.isEmpty else { return nil }
        return DockEntry(id: "other:\(path ?? number)", kind: .other(name: name), isRight: isRight, raw: raw)
    }

    /// Свой значок узнаётся и по месту: идентификатор Dock дописывает в запись не сразу.
    private func bundleId(ofTileAt path: String) -> String? {
        guard path.hasPrefix(tilesPath + "/") else { return nil }
        let id = path.dropFirst(tilesPath.count + 1).prefix { $0 != "/" }
        return id.isEmpty ? nil : SystemDockTile.bundleIdentifier(main: main, id: String(id))
    }

    /// Что записать в настройки Dock. Программы и виджеты — слева от черты, папки — справа.
    public func write(_ entries: [DockEntry]) -> [String: [[String: Any]]] {
        [Self.appsKey: entries.filter { !$0.isRight }.map(tile), Self.foldersKey: entries.filter(\.isRight).map(tile)]
    }

    /// В Dock уже стоит ровно этот ряд. Сравниваются места файлов, а не номера записей: у переименованной группы пакет
    /// называется иначе, и прежняя запись вела бы в пустоту.
    public func isShown(_ entries: [DockEntry], in prefs: [String: Any]) -> Bool {
        func places(_ row: [String: Any], _ key: String) -> [String] {
            (row[key] as? [[String: Any]] ?? []).map { tile in
                Self.path(in: tile["tile-data"] as? [String: Any] ?? [:]) ?? tile["tile-type"] as? String ?? ""
            }
        }
        let wanted = write(entries)
        return [Self.appsKey, Self.foldersKey].allSatisfy { places(wanted, $0) == places(prefs, $0) }
    }

    private func tile(_ entry: DockEntry) -> [String: Any] {
        if let raw = entry.raw, let tile = (try? PropertyListSerialization.propertyList(from: raw, format: nil)) as? [String: Any] { return tile }
        func file(_ path: String, _ label: String, _ type: String, _ bundleId: String? = nil) -> [String: Any] {
            var data: [String: Any] = ["file-data": ["_CFURLString": URL(fileURLWithPath: path, isDirectory: true).absoluteString, "_CFURLStringType": 15],
                                       "file-label": label]
            data["bundle-identifier"] = bundleId
            return ["tile-type": type, "tile-data": data]
        }
        switch entry.kind {
        case .app(let app): return file(app.path, app.name, "file-tile", app.bundleId)
        case .folder(let path): return file(path, entry.name, "directory-tile")
        case .widget(let widget):
            let tile = SystemDockTile(widget)
            return file("\(tilesPath)/\(tile.id)/\(tile.appName)", widget.name, "file-tile", tile.bundleIdentifier(main: main))
        case .spacer, .other:
            var tile: [String: Any] = ["tile-type": "small-spacer-tile", "tile-data": ["file-label": ""]]
            tile["GUID"] = UInt32(entry.id.dropFirst("spacer:".count)).map(NSNumber.init)
            return tile
        }
    }

    /// «Недавние» без того, что стоит в новом ряду: иначе программа показывалась бы в Dock дважды. Виджетам там тоже не место.
    public func recents(_ prefs: [String: Any], with entries: [DockEntry]) -> [[String: Any]] {
        let inRow = Set(entries.map(\.id))
        return (prefs[Self.recentsKey] as? [[String: Any]] ?? []).filter { tile in
            guard let bundleId = (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String else { return true }
            return !inRow.contains("app:\(bundleId)") && !bundleId.hasPrefix(SystemDockTile.identifierPrefix(main: main))
        }
    }

    private static func path(in data: [String: Any]) -> String? {
        guard let file = data["file-data"] as? [String: Any], let string = file["_CFURLString"] as? String,
              let url = URL(string: string), url.isFileURL else { return nil }
        let path = url.path
        return path.isEmpty ? nil : path
    }
}
