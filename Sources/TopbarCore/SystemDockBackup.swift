import Foundation

/// Прежние настройки системного Dock, которые topbar меняет, чтобы его спрятать. nil — ключа не было.
public struct SystemDockBackup: Codable, Equatable, Sendable {
    /// Задержка выезда, при которой системный Dock на обычном столе не появляется.
    public static let hiddenDelay: Double = 1000
    /// Сторона, на которую уводится нижний Dock: в полноэкранном режиме он выезжает по нажиму мышью на свой край,
    /// задержка на это не действует, и внизу оказывалось два Dock.
    public static let asideOrientation = "left"

    public var autohide: Bool?
    public var delay: Double?
    /// topbar увёл Dock снизу вбок, и при возврате его надо вернуть вниз. nil — копия версии, которая этого не делала.
    public var movedAside: Bool?

    public init(autohide: Bool?, delay: Double?, movedAside: Bool? = nil) {
        self.autohide = autohide
        self.delay = delay
        self.movedAside = movedAside
    }

    /// Что считать прежним перед тем, как прятать. Аргументы — настройки системного Dock сейчас,
    /// `stored` — копия прошлого запуска, не успевшего его вернуть. Своя же задержка не запоминается как прежняя.
    public static func before(autohide: Bool?, delay: Double?, orientation: String?,
                              stored: SystemDockBackup?) -> SystemDockBackup {
        let isBottom = orientation == nil || orientation == "bottom"
        guard delay == hiddenDelay else {
            return SystemDockBackup(autohide: autohide, delay: delay, movedAside: isBottom)
        }
        guard var backup = stored else {
            return SystemDockBackup(autohide: nil, delay: nil, movedAside: isBottom || orientation == asideOrientation)
        }
        backup.movedAside = backup.movedAside == true || isBottom
        return backup
    }

    /// Оболочка для сторожа: вернуть прежнее и перезапустить Dock.
    public var restoreScript: String {
        let domain = "com.apple.dock"
        var steps = [
            autohide.map { "defaults write \(domain) autohide -bool \($0)" } ?? "defaults delete \(domain) autohide",
            delay.map { "defaults write \(domain) autohide-delay -float \($0)" } ?? "defaults delete \(domain) autohide-delay",
        ]
        // Без ключа Dock стоит снизу.
        if movedAside == true { steps.append("defaults delete \(domain) orientation") }
        steps.append("killall Dock")
        return steps.joined(separator: "; ")
    }
}
