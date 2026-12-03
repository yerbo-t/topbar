import AppKit
import TopbarCore

/// Настройки системного Dock: спрятать и вернуть. Меняются только `autohide` и `autohide-delay`.
enum SystemDock {
    private static let domain = "com.apple.dock" as CFString

    static func preferences() -> [String: Any] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    static var isHidden: Bool { (preferences()["autohide-delay"] as? NSNumber)?.doubleValue == SystemDockBackup.hiddenDelay }

    static func current() -> SystemDockBackup {
        let prefs = preferences()
        return SystemDockBackup(autohide: (prefs["autohide"] as? NSNumber)?.boolValue,
                                delay: (prefs["autohide-delay"] as? NSNumber)?.doubleValue)
    }

    static func hide() {
        write(autohide: true, delay: SystemDockBackup.hiddenDelay)
    }

    static func restore(_ backup: SystemDockBackup) {
        write(autohide: backup.autohide, delay: backup.delay)
    }

    private static func write(autohide: Bool?, delay: Double?) {
        CFPreferencesSetAppValue("autohide" as CFString, autohide.map { $0 as CFBoolean }, domain)
        CFPreferencesSetAppValue("autohide-delay" as CFString, delay.map { $0 as CFNumber }, domain)
        CFPreferencesAppSynchronize(domain)
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        kill.arguments = ["Dock"]
        try? kill.run()
        kill.waitUntilExit()
    }

    /// Сторож на случай падения или `kill -9`: отдельная оболочка ждёт, пока topbar исчезнет, и возвращает прежнее.
    static func startWatchdog(_ backup: SystemDockBackup) -> Process? {
        let watchdog = Process()
        watchdog.executableURL = URL(fileURLWithPath: "/bin/sh")
        watchdog.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 2; done; \(backup.restoreScript)"]
        return (try? watchdog.run()) == nil ? nil : watchdog
    }
}
