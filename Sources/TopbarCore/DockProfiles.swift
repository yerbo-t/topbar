import Foundation

/// Один набор своего Dock под задачу: что в ряду и как он выглядит.
public struct DockProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var items: [DockItem]
    public var style: DockStyle
    public init(id: String, name: String, items: [DockItem], style: DockStyle) {
        self.id = id
        self.name = name
        self.items = items
        self.style = style
    }

    /// Виджет из более новой версии пропускается: иначе после отката сборки пропал бы весь ряд.
    private struct KnownItem: Decodable {
        let item: DockItem?
        init(from decoder: Decoder) throws { item = try? DockItem(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        items = try values.decode([KnownItem].self, forKey: .items).compactMap(\.item)
        style = try values.decode(DockStyle.self, forKey: .style)
    }
}

/// Профили своего Dock. Хотя бы один есть всегда, и один из них активный.
public struct DockProfiles: Codable, Equatable, Sendable {
    public static let firstName = "Основной"
    public private(set) var profiles: [DockProfile]
    public private(set) var activeId: String

    /// Первый профиль: из того, что было настроено до появления профилей (или пустой).
    public init(items: [DockItem] = [], style: DockStyle = DockStyle()) {
        profiles = [DockProfile(id: "main", name: Self.firstName, items: items, style: style)]
        activeId = "main"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try values.decode([DockProfile].self, forKey: .profiles)
        profiles = stored.isEmpty ? DockProfiles().profiles : stored
        let active = (try? values.decode(String.self, forKey: .activeId)) ?? ""
        activeId = stored.contains { $0.id == active } ? active : profiles[0].id
    }

    private var activeIndex: Int { profiles.firstIndex { $0.id == activeId } ?? 0 }

    public var active: DockProfile {
        get { profiles[activeIndex] }
        set { profiles[activeIndex] = newValue }
    }

    public mutating func select(_ id: String) {
        if profiles.contains(where: { $0.id == id }) { activeId = id }
    }

    /// Новый профиль — копия активного, и сразу активный: настраивать проще от готового, чем с пустого.
    public mutating func add(id: String, name: String) {
        var copy = active
        copy.id = id
        copy.name = free(name)
        profiles.append(copy)
        activeId = id
    }

    /// Последний профиль не удаляется.
    public mutating func remove(_ id: String) {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles.remove(at: index)
        if activeId == id { activeId = profiles[max(index - 1, 0)].id }
    }

    public mutating func rename(_ id: String, to name: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].name = name
    }

    private func free(_ name: String) -> String {
        let taken = Set(profiles.map(\.name))
        guard taken.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) } ?? name
    }
}
