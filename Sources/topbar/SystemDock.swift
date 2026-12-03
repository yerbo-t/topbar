import AppKit
import TopbarCore

/// Настройки системного Dock: спрятать и вернуть. Меняются только `autohide`, `autohide-delay` и, пока свой Dock включён, `orientation`.
enum SystemDock {
    private static let domain = "com.apple.dock" as CFString

    static func preferences() -> [String: Any] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    static var isHidden: Bool { (preferences()["autohide-delay"] as? NSNumber)?.doubleValue == SystemDockBackup.hiddenDelay }

    /// Что запомнить перед тем, как прятать; `stored` — копия, оставшаяся с прошлого раза.
    static func backup(stored: SystemDockBackup?) -> SystemDockBackup {
        let prefs = preferences()
        return .before(autohide: (prefs["autohide"] as? NSNumber)?.boolValue,
                       delay: (prefs["autohide-delay"] as? NSNumber)?.doubleValue,
                       orientation: prefs["orientation"] as? String, stored: stored)
    }

    static func hide(_ backup: SystemDockBackup) {
        if backup.movedAside == true { set("orientation", SystemDockBackup.asideOrientation as CFString) }
        apply(autohide: true, delay: SystemDockBackup.hiddenDelay)
    }

    static func restore(_ backup: SystemDockBackup) {
        // Без ключа Dock стоит снизу.
        if backup.movedAside == true { set("orientation", nil) }
        apply(autohide: backup.autohide, delay: backup.delay)
    }

    private static func set(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
    }

    private static func apply(autohide: Bool?, delay: Double?) {
        set("autohide", autohide.map { $0 as CFBoolean })
        set("autohide-delay", delay.map { $0 as CFNumber })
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
