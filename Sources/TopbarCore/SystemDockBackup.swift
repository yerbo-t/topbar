import Foundation

/// Прежние настройки системного Dock, которые topbar меняет, чтобы его спрятать. nil — ключа не было.
public struct SystemDockBackup: Codable, Equatable, Sendable {
    /// Задержка выезда, при которой системный Dock на деле не появляется.
    public static let hiddenDelay: Double = 1000

    public var autohide: Bool?
    public var delay: Double?

    /// Прочитанное перед тем, как прятать. Своя же задержка не запоминается как прежняя: она осталась от прошлого раза.
    public init(autohide: Bool?, delay: Double?) {
        let isOwn = delay == Self.hiddenDelay
        self.autohide = isOwn ? nil : autohide
        self.delay = isOwn ? nil : delay
    }

    /// Оболочка для сторожа: вернуть прежнее и перезапустить Dock.
    public var restoreScript: String {
        let domain = "com.apple.dock"
        let hide = autohide.map { "defaults write \(domain) autohide -bool \($0)" } ?? "defaults delete \(domain) autohide"
        let wait = delay.map { "defaults write \(domain) autohide-delay -float \($0)" } ?? "defaults delete \(domain) autohide-delay"
        return "\(hide); \(wait); killall Dock"
    }
}
