import Foundation

/// Установленные приложения для выбора в окне настроек.
public enum InstalledApps {
    /// Приложения из папок (без захода внутрь пакетов и в подпапки), по алфавиту; одно на идентификатор — из первой папки.
    public static func scan(_ directories: [String]) -> [DockApp] {
        let files = FileManager.default
        var found: [String: DockApp] = [:]
        for directory in directories {
            for entry in (try? files.contentsOfDirectory(atPath: directory)) ?? [] where entry.hasSuffix(".app") {
                let path = (directory as NSString).appendingPathComponent(entry)
                guard let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist"),
                      let bundleId = info["CFBundleIdentifier"] as? String, found[bundleId] == nil else { continue }
                found[bundleId] = DockApp(bundleId: bundleId, path: path, name: (entry as NSString).deletingPathExtension)
            }
        }
        return found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func matching(_ query: String, in apps: [DockApp]) -> [DockApp] {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(wanted) }
    }
}
