/// Вкладка левой панели раскрытого острова.
public enum IslandTab: String, CaseIterable, Sendable {
    case icons, mac, clipboard, widgets

    public var title: String {
        switch self {
        case .icons: return "Значки"
        case .mac: return "Mac"
        case .clipboard: return "Буфер"
        case .widgets: return "Виджеты"
        }
    }

    /// Пока владелец не выбирал: значки, если что-то закреплено, иначе состояние Mac — пустая вкладка никому не нужна.
    public static func resolve(stored: String?, hasPins: Bool) -> IslandTab {
        stored.flatMap(IslandTab.init) ?? (hasPins ? .icons : .mac)
    }
}
