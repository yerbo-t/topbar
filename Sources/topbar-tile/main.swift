import AppKit
import TopbarCore
import UniformTypeIdentifiers

// Значок в системном Dock: отдельная маленькая программа, которую собирает и запускает topbar.
// Без topbar не запускается вручную: настройки лежат рядом с пакетом, путь к ним — в Info.plist.
let arguments = CommandLine.arguments
func value(after flag: String) -> String? {
    arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
}
let configPath = value(after: "--config") ?? Bundle.main.object(forInfoDictionaryKey: SystemDockTile.configKey) as? String ?? ""

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let icon = value(after: "--write-icon") {
        // Значок самого пакета: его Dock показывает, пока закреплённый значок не запущен.
        let face = TileFace(model: TileModel(configPath: configPath), isDark: TileLook.isDark)
        exit(face.write(to: icon, side: 512, as: .icns) ? 0 : 1)
    }
    if let picture = value(after: "--debug-picture") {
        // Снимок значка с данными из state.json: вид проверяется без Dock.
        let model = TileModel(configPath: configPath)
        model.restore()
        exit(TileFace(model: model, isDark: arguments.contains("--dark")).write(to: picture, side: 256, as: .png) ? 0 : 1)
    }
    let delegate = TileDelegate(configPath: configPath)
    app.delegate = delegate
    // Живой значок бывает только у обычной программы.
    app.setActivationPolicy(.regular)
    app.mainMenu = TileDelegate.mainMenu()
    app.run()
}
