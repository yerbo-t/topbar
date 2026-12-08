import Foundation

/// Одна ячейка ряда.
public struct DockTile: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case item(DockItem)
        /// Запущенное, но не закреплённое.
        case running(DockApp)
        case separator(String)
        case trash
    }
    public var kind: Kind
    public var isRunning: Bool
    public init(_ kind: Kind, isRunning: Bool = false) { self.kind = kind; self.isRunning = isRunning }

    public var id: String {
        switch kind {
        case .item(let item): item.id
        case .running(let app): "app:\(app.bundleId)"
        case .separator(let name): "separator:\(name)"
        case .trash: "trash"
        }
    }
}

/// Состав ряда и его изменения.
public enum DockLayout {
    /// Закреплённое, затем запущенное незакреплённое, затем папки и корзина.
    public static func tiles(items: [DockItem], running: [DockApp]) -> [DockTile] {
        let runningIds = Set(running.map(\.bundleId))
        var pinned = Set<String>()
        var tiles: [DockTile] = []
        var folders: [DockTile] = []
        for item in items {
            switch item {
            case .app(let app):
                pinned.insert(app.bundleId)
                tiles.append(DockTile(.item(item), isRunning: runningIds.contains(app.bundleId)))
            case .group(let group):
                pinned.formUnion(group.apps.map(\.bundleId))
                tiles.append(DockTile(.item(item), isRunning: group.apps.contains { runningIds.contains($0.bundleId) }))
            case .folder: folders.append(DockTile(.item(item)))
            case .spacer, .music, .date, .timer, .events, .weather: tiles.append(DockTile(.item(item)))
            }
        }
        let others = running.filter { !pinned.contains($0.bundleId) }
        if !others.isEmpty {
            tiles.append(DockTile(.separator("running")))
            tiles += others.map { DockTile(.running($0), isRunning: true) }
        }
        tiles.append(DockTile(.separator("end")))
        tiles += folders
        tiles.append(DockTile(.trash))
        return tiles
    }

    public static func pinning(_ app: DockApp, in items: [DockItem]) -> [DockItem] {
        guard !contains(app.bundleId, in: items) else { return items }
        return adding(.app(app), to: items)
    }

    /// Добавить в конец ряда: перед папками.
    public static func adding(_ item: DockItem, to items: [DockItem]) -> [DockItem] {
        var result = items
        let end = items.firstIndex { if case .folder = $0 { true } else { false } } ?? items.count
        result.insert(item, at: end)
        return result
    }

    public static func removing(_ id: String, from items: [DockItem]) -> [DockItem] { items.filter { $0.id != id } }

    /// Перетаскивание: `id` встаёт на место `target`.
    public static func moving(_ id: String, onto target: String, in items: [DockItem]) -> [DockItem] {
        guard id != target, let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == target }) else { return items }
        var result = items
        let item = result.remove(at: from)
        result.insert(item, at: to)
        return result
    }

    /// Положить приложение в группу; `groupId == nil` — новая группа на месте приложения.
    public static func grouping(_ app: DockApp, into groupId: String?, newId: String, in items: [DockItem]) -> [DockItem] {
        if let groupId, items.contains(where: { if case .group(let group) = $0 { group.id == groupId && group.apps.contains(app) } else { false } }) { return items }
        let place = items.firstIndex { $0.id == "app:\(app.bundleId)" }
        var result = taking(app.bundleId, from: items)
        if let groupId {
            guard let index = result.firstIndex(where: { $0.id == "group:\(groupId)" }), case .group(var group) = result[index] else { return items }
            group.apps.append(app)
            result[index] = .group(group)
            return result
        }
        let group = DockItem.group(DockGroup(id: newId, name: "Группа", apps: [app]))
        guard let place else { return adding(group, to: result) }
        result.insert(group, at: min(place, result.count))
        return result
    }

    /// Расформировать: приложения встают на место группы.
    public static func ungrouping(_ groupId: String, in items: [DockItem]) -> [DockItem] {
        items.flatMap { item -> [DockItem] in
            if case .group(let group) = item, group.id == groupId { return group.apps.map(DockItem.app) }
            return [item]
        }
    }

    public static func renaming(_ groupId: String, to name: String, in items: [DockItem]) -> [DockItem] {
        items.map { item in
            guard case .group(var group) = item, group.id == groupId else { return item }
            group.name = name
            return .group(group)
        }
    }

    /// Убрать приложение отовсюду, где закреплено; опустевшая группа исчезает.
    public static func taking(_ bundleId: String, from items: [DockItem]) -> [DockItem] {
        items.compactMap { item in
            switch item {
            case .app(let app) where app.bundleId == bundleId: return nil
            case .group(var group) where group.apps.contains(where: { $0.bundleId == bundleId }):
                group.apps.removeAll { $0.bundleId == bundleId }
                return group.apps.isEmpty ? nil : .group(group)
            default: return item
            }
        }
    }

    private static func contains(_ bundleId: String, in items: [DockItem]) -> Bool { taking(bundleId, from: items) != items }
}
