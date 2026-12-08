import AppKit
import TopbarCore

// Живой значок системного Dock. topbar собирает из этой программы отдельный пакет на каждый значок;
// что показывать, она читает из config.json, путь к которому лежит в Info.plist пакета.
let arguments = CommandLine.arguments
func value(after flag: String) -> String? {
    arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
}
let configPath = value(after: "--config") ?? Bundle.main.object(forInfoDictionaryKey: SystemDockTile.configKey) as? String ?? ""

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let icon = value(after: "--write-icon") {
        // Значок самого пакета: его Dock показывает, пока закреплённый значок не запущен.
        exit(TileConfigFile.load(configPath).map { TileFace.writeIcon($0, to: icon) } == true ? 0 : 1)
    }
    let delegate = TileDelegate(configPath: configPath)
    app.delegate = delegate
    // Живой значок бывает только у обычной программы.
    app.setActivationPolicy(.regular)
    app.mainMenu = TileDelegate.mainMenu()
    app.run()
}
