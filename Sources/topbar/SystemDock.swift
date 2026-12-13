import AppKit
import TopbarCore

/// До 0.4 topbar умел заменять системный Dock своим и прятал системный. Оборвись тот запуск, Dock остался бы спрятанным:
/// возвращаем его и забываем настройки своего Dock, больше здесь ничего нет.
enum SystemDock {
    private static let backupKey = "dockSystemBackup"
    private static let ownDockKeys = ["dockEnabled", "dockItems", "dockProfiles", "dockStyle", "dockWasUsed"]
    private static let domain = "com.apple.dock" as CFString

    static func cleanUpAfterOwnDock() {
        let defaults = UserDefaults.standard
        for key in ownDockKeys { defaults.removeObject(forKey: key) }
        guard let data = defaults.data(forKey: backupKey), let backup = try? JSONDecoder().decode(SystemDockBackup.self, from: data) else { return }
        defaults.removeObject(forKey: backupKey)
        CFPreferencesAppSynchronize(domain)
        let delay = (CFPreferencesCopyAppValue("autohide-delay" as CFString, domain) as? NSNumber)?.doubleValue
        guard delay == SystemDockBackup.hiddenDelay else { return }
        // Без ключа Dock стоит снизу.
        if backup.movedAside == true { CFPreferencesSetAppValue("orientation" as CFString, nil, domain) }
        CFPreferencesSetAppValue("autohide" as CFString, backup.autohide.map { $0 as CFBoolean }, domain)
        CFPreferencesSetAppValue("autohide-delay" as CFString, backup.delay.map { $0 as CFNumber }, domain)
        CFPreferencesAppSynchronize(domain)
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        kill.arguments = ["Dock"]
        try? kill.run()
    }
}
