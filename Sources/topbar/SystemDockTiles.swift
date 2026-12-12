import AppKit
import TopbarCore

/// Виджеты в системном Dock: собирает пакет на каждый нужный значок, запускает и закрывает их.
@MainActor
final class SystemDockTiles: ObservableObject {
    private static let stampName = "stamp"

    /// Что не получилось в последний раз — показывается в окне программы.
    @Published private(set) var failure: String?
    private var work: Task<Void, Never>?
    let root: URL
    let main: String
    private let program = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(SystemDockTile.executableName)

    init(main: String, root: URL) {
        self.main = main
        self.root = root
    }

    /// Собрать пакеты, не запуская: Dock должен найти их на месте, когда прочтёт новый ряд.
    func prepare(_ widgets: [DockWidget]) async {
        await queue { await self.reconcile(widgets, groups: nil, commands: []) }
    }

    /// Запустить нужные значки и закрыть остальные. `groups` и `commands` — группы всех профилей и свои виджеты:
    /// пакет пропавшего удаляется.
    func run(_ widgets: [DockWidget], groups: [DockGroup], commands: [DockCommand]) async {
        await queue { await self.reconcile(widgets, groups: groups, commands: commands) }
    }

    /// Проходы идут строго по очереди: два одновременных запустили бы значок дважды.
    private func queue(_ pass: @escaping @MainActor () async -> Void) async {
        let previous = work
        let next = Task { await previous?.value; await pass() }
        work = next
        await next.value
    }

    func stop() {
        work?.cancel()
        running(prefix: SystemDockTile.identifierPrefix(main: main)).forEach { $0.terminate() }
    }

    private func reconcile(_ widgets: [DockWidget], groups: [DockGroup]?, commands: [DockCommand]) async {
        var problem: String?
        if let groups {
            let stored = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            for id in stored where !widgets.contains(where: { $0.tileId == id }) {
                await quit(SystemDockTile.bundleIdentifier(main: main, id: id))
            }
            for id in SystemDockTile.orphans(stored, groups: groups, commands: commands) {
                try? FileManager.default.removeItem(at: root.appendingPathComponent(id))
            }
        }
        for tile in widgets.map(SystemDockTile.init) {
            do {
                try await refresh(tile)
                if groups != nil { try await launch(tile) }
            } catch {
                problem = "Значок «\(tile.config.name)» не запустился: \(error.localizedDescription)"
            }
        }
        failure = problem
    }

    /// Пересобрать пакет, если сменились настройки значка, сама его программа или вид значков macOS.
    private func refresh(_ tile: SystemDockTile) async throws {
        guard let program else { return }
        let files = FileManager.default
        let folder = root.appendingPathComponent(tile.id)
        let attributes = try files.attributesOfItem(atPath: program.path)
        let look = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
        let version = "\(attributes[.size] ?? 0) \((attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) \(look)"
        let stamp = tile.stamp(program: version)
        let stampFile = folder.appendingPathComponent(Self.stampName)
        guard (try? String(contentsOf: stampFile, encoding: .utf8)) != stamp || !files.fileExists(atPath: folder.appendingPathComponent(tile.appName).path)
        else { return }
        await quit(tile.bundleIdentifier(main: main))
        try build(tile, in: folder, program: program)
        try stamp.write(to: stampFile, atomically: true, encoding: .utf8)
    }

    private func launch(_ tile: SystemDockTile) async throws {
        guard running(tile.bundleIdentifier(main: main)).isEmpty else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: root.appendingPathComponent(tile.id).appendingPathComponent(tile.appName), configuration: configuration)
    }

    private func build(_ tile: SystemDockTile, in folder: URL, program: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Старый пакет мог называться иначе: группу переименовали.
        for name in try files.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".app") {
            try files.removeItem(at: folder.appendingPathComponent(name))
        }
        let config = folder.appendingPathComponent(SystemDockTile.configName)
        try JSONEncoder().encode(tile.config).write(to: config, options: .atomic)
        let bundle = folder.appendingPathComponent(tile.appName)
        let contents = bundle.appendingPathComponent("Contents")
        let executable = contents.appendingPathComponent("MacOS/\(SystemDockTile.executableName)")
        try files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createDirectory(at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try files.copyItem(at: program, to: executable)
        // Копия наследует карантин скачанного topbar, а разрешение «Всё равно открыть» на неё не переходит: macOS не открыла бы значок.
        removexattr(executable.path, "com.apple.quarantine", 0)
        let plist = try PropertyListSerialization.data(fromPropertyList: tile.infoPlist(main: main, configPath: config.path),
                                                       format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try command(executable.path, ["--config", config.path, "--write-icon", contents.appendingPathComponent("Resources/icon.icns").path])
        // Сертификата на Mac пользователя нет: подпись ad-hoc, чтобы пакет был целым.
        try command("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path])
    }

    private func command(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.executableLoad, userInfo: [NSLocalizedDescriptionKey: "\(process.executableURL?.lastPathComponent ?? path): код \(process.terminationStatus)"])
        }
    }

    private func running(_ identifier: String) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
    }

    private func running(prefix: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier?.hasPrefix(prefix) == true }
    }

    /// Дождаться выхода: открытие ещё не вышедшей программы лишь вернуло бы старую.
    private func quit(_ identifier: String) async {
        let apps = running(identifier)
        apps.forEach { $0.terminate() }
        for _ in 0..<30 where apps.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        apps.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }
}
