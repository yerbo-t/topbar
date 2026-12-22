import Foundation

/// Набор системного Dock под задачу.
public struct SystemDockProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// «#rrggbb» — цвет на значке профиля.
    public var color: String
    public var entries: [DockEntry]
    /// `tilesize` системного Dock. nil — настройки не было, размер по умолчанию.
    public var size: Double?

    public init(id: String, name: String, color: String, entries: [DockEntry], size: Double?) {
        self.id = id
        self.name = name
        self.color = color
        self.entries = entries
        self.size = size
    }

    public var widgets: [DockWidget] { entries.compactMap(\.widget) }

    /// Запись из более новой версии (незнакомый виджет) пропускается: иначе после отката сборки не читались бы все профили,
    /// и первая же правка затёрла бы прежний ряд для «Вернуть как было».
    private struct KnownEntry: Decodable {
        let entry: DockEntry?
        init(from decoder: Decoder) throws { entry = try? DockEntry(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        color = try values.decode(String.self, forKey: .color)
        entries = try values.decode([KnownEntry].self, forKey: .entries).compactMap(\.entry)
        size = try values.decodeIfPresent(Double.self, forKey: .size)
    }
}

/// Профили системного Dock. Хотя бы один есть всегда, и один из них активный.
public struct SystemDockProfiles: Codable, Equatable, Sendable {
    public static let sizes: ClosedRange<Double> = 32...128
    public static let colors = ["#2f6fe4", "#1f9d55", "#c2477f", "#b8691c", "#7a4fd0", "#1a8fa6", "#b03a2e"]

    public private(set) var profiles: [SystemDockProfile]
    public private(set) var activeId: String
    /// Ряд, каким он был до первой правки topbar.
    public let original: SystemDockProfile
    /// Свои виджеты всех профилей и те, что сейчас ни в одном не стоят: убрать из профиля — не значит удалить.
    public private(set) var commands: [DockCommand]

    public init(entries: [DockEntry], size: Double?) {
        original = SystemDockProfile(id: "main", name: "Основной", color: Self.colors[0], entries: entries, size: size)
        profiles = [original]
        activeId = original.id
        commands = []
    }

    /// Книга, записанная до своих виджетов, читается без них.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try values.decode([SystemDockProfile].self, forKey: .profiles)
        activeId = try values.decode(String.self, forKey: .activeId)
        original = try values.decode(SystemDockProfile.self, forKey: .original)
        commands = try values.decodeIfPresent([DockCommand].self, forKey: .commands) ?? []
    }

    private var activeIndex: Int { profiles.firstIndex { $0.id == activeId } ?? 0 }

    public var active: SystemDockProfile {
        get { profiles[activeIndex] }
        set { profiles[activeIndex] = newValue }
    }

    /// Группы всех профилей, каждая один раз.
    public var groups: [DockGroup] {
        var seen: Set<String> = []
        return profiles.flatMap(\.widgets).compactMap { widget in
            guard case .group(let group) = widget, seen.insert(group.id).inserted else { return nil }
            return group
        }
    }

    public mutating func select(_ id: String) {
        if profiles.contains(where: { $0.id == id }) { activeId = id }
    }

    /// Сочетания клавиш: ⌃⌥ и цифра — профиль по порядку, с первого по девятый.
    public static let shortcutLimit = 9

    public func id(forShortcut digit: Int) -> String? {
        (1...min(profiles.count, Self.shortcutLimit)).contains(digit) ? profiles[digit - 1].id : nil
    }

    public func shortcut(of id: String) -> String? {
        guard let index = profiles.firstIndex(where: { $0.id == id }), index < Self.shortcutLimit else { return nil }
        return "⌃⌥\(index + 1)"
    }

    /// Новый профиль — копия активного, и сразу активный. `size` — размер, которым ряд нарисован сейчас:
    /// длинный ряд система ужимает, и короткий с тем же числом в настройках вышел бы огромным.
    public mutating func add(id: String, name: String, size: Double?) {
        let taken = Set(profiles.map(\.name)), used = Set(profiles.map(\.color))
        var copy = active
        copy.id = id
        copy.name = taken.contains(name) ? (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) } ?? name : name
        copy.color = Self.colors.first { !used.contains($0) } ?? Self.colors[profiles.count % Self.colors.count]
        copy.size = size ?? copy.size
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

    /// Поставить профиль на место другого. Номер ⌃⌥ идёт за местом; активный профиль не меняется.
    public mutating func moveProfile(_ id: String, onto target: String) {
        guard let from = profiles.firstIndex(where: { $0.id == id }), let to = profiles.firstIndex(where: { $0.id == target }) else { return }
        profiles.insert(profiles.remove(at: from), at: to)
    }

    // MARK: ряд активного профиля

    public func contains(_ id: String) -> Bool { active.entries.contains { $0.id == id } }

    /// Программы и виджеты встают в конец своей половины ряда, виджет «Профиль» — первым.
    public mutating func insert(_ entry: DockEntry) {
        guard !contains(entry.id) else { return }
        if entry.widget == .profile { return active.entries.insert(entry, at: 0) }
        let end = entry.isRight ? active.entries.count : active.entries.lastIndex { !$0.isRight }.map { $0 + 1 } ?? 0
        active.entries.insert(entry, at: end)
    }

    public mutating func removeEntry(_ id: String) { active.entries.removeAll { $0.id == id } }

    /// Поставить запись на место другой. Через черту записи не переходят: папка слева от неё стоять не может.
    public mutating func move(_ id: String, onto target: String) {
        guard let from = active.entries.firstIndex(where: { $0.id == id }), let to = active.entries.firstIndex(where: { $0.id == target }),
              active.entries[from].isRight == active.entries[to].isRight else { return }
        active.entries.insert(active.entries.remove(at: from), at: to)
    }

    // MARK: свои виджеты

    /// Новый свой виджет — сразу в ряд текущего профиля, цветом, которого среди своих виджетов ещё нет.
    public mutating func addCommand(id: String, name: String) -> DockCommand {
        let used = Set(commands.map(\.color))
        let command = DockCommand(id: id, name: name, command: "", color: Self.colors.first { !used.contains($0) } ?? Self.colors[commands.count % Self.colors.count])
        commands.append(command)
        insert(.widget(.command(command)))
        return command
    }

    /// Свой виджет один на все профили: правка видна везде, где он стоит. Пустое название — «Свой виджет».
    public mutating func update(_ command: DockCommand) {
        guard let index = commands.firstIndex(where: { $0.id == command.id }) else { return }
        var command = command
        if command.name.trimmingCharacters(in: .whitespaces).isEmpty { command.name = "Свой виджет" }
        commands[index] = command
        let changed = DockEntry.widget(.command(command))
        for index in profiles.indices {
            profiles[index].entries = profiles[index].entries.map { $0.id == changed.id ? changed : $0 }
        }
    }

    /// Удалить совсем: из списка и из всех профилей.
    public mutating func deleteCommand(_ id: String) {
        guard let command = commands.first(where: { $0.id == id }) else { return }
        commands.removeAll { $0.id == id }
        let entryId = DockEntry.widget(.command(command)).id
        for index in profiles.indices { profiles[index].entries.removeAll { $0.id == entryId } }
    }

    /// Группа одна на все профили: правка видна везде, где она стоит.
    public mutating func update(_ group: DockGroup) {
        let changed = DockEntry.widget(.group(group))
        for index in profiles.indices {
            profiles[index].entries = profiles[index].entries.map { $0.id == changed.id ? changed : $0 }
        }
    }
}
