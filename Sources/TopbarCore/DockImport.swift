import Foundation

/// Перенос закреплённого из настроек системного Dock (`com.apple.dock`).
public enum DockImport {
    public static func items(from prefs: [String: Any]) -> [DockItem] {
        var items: [DockItem] = [.app(.finder)]       // Finder в системном Dock стоит всегда и в настройках не записан
        var spacers = 0
        for tile in prefs["persistent-apps"] as? [[String: Any]] ?? [] {
            if (tile["tile-type"] as? String)?.hasSuffix("spacer-tile") == true {
                spacers += 1
                items.append(.spacer(id: "imported-\(spacers)"))
            } else if let data = tile["tile-data"] as? [String: Any], let bundleId = data["bundle-identifier"] as? String,
                      let path = path(in: data), bundleId != DockApp.finder.bundleId,
                      !items.contains(where: { $0.id == "app:\(bundleId)" }) {
                let name = data["file-label"] as? String ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                items.append(.app(DockApp(bundleId: bundleId, path: path, name: name)))
            }
        }
        for tile in prefs["persistent-others"] as? [[String: Any]] ?? [] {
            if tile["tile-type"] as? String == "directory-tile", let data = tile["tile-data"] as? [String: Any], let path = path(in: data) {
                items.append(.folder(path: path))
            }
        }
        return items
    }

    private static func path(in data: [String: Any]) -> String? {
        guard let file = data["file-data"] as? [String: Any], let string = file["_CFURLString"] as? String,
              let url = URL(string: string), url.isFileURL else { return nil }
        let path = url.path
        return path.isEmpty ? nil : path
    }
}
