import Foundation

/// Где в окне «Яндекс Музыки» сердечко играющего трека. Системной команды «нравится» это приложение не объявляет
/// (замер 2026-12-25), поэтому кнопку ищем в дереве «Универсального доступа». Сердечек на странице много: своё — то, что
/// стоит в одном блоке с «назад» и «вперёд», а в этом блоке написано название играющего трека.
public enum LikeButton {
    public static let bundleId = "ru.yandex.desktop.music"

    /// Кнопка или надпись; `path` — номера детей от окна до неё.
    public struct Control: Equatable, Sendable {
        public var role: String
        public var label: String
        public var path: [Int]
        public init(role: String, label: String, path: [Int]) { (self.role, self.label, self.path) = (role, label, path) }
    }

    /// Больше надписей и кнопок в панели плеера не бывает: блок крупнее — это уже страница, и название в нём может
    /// принадлежать списку треков, а не плееру.
    static let barLimit = 40

    /// Номера сердечка и названия играющего трека в `controls`; `nil` — не нашли или нашли не наверняка: лайк чужому треку
    /// хуже, чем без кнопки.
    public static func find(in controls: [Control], title: String) -> (heart: Int, title: Int)? {
        func button(_ label: String) -> Control? { controls.first { $0.role == "AXButton" && $0.label == label } }
        guard let previous = button("Предыдущая песня"), let next = button("Следующая песня") else { return nil }
        let shared = zip(previous.path, next.path).prefix { $0 == $1 }.count
        // От общего блока «назад» и «вперёд» наружу, пока сердечко в блоке одно и блок ещё похож на панель.
        for depth in stride(from: shared, through: 0, by: -1) {
            let block = previous.path.prefix(depth)
            let inside = controls.indices.filter { controls[$0].path.starts(with: block) }
            let hearts = inside.filter { controls[$0].role == "AXCheckBox" && controls[$0].label == "Нравится" }
            if hearts.count > 1 || inside.count > barLimit { return nil }
            if let heart = hearts.first, let name = inside.first(where: { controls[$0].label == title }) { return (heart, name) }
        }
        return nil
    }
}
