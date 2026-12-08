import AppKit
import TopbarCore

/// Живые значки в системном Dock: собирает пакет на каждый включённый значок, запускает и закрывает их.
/// Настройки самого системного Dock не трогает: закрепить значок на месте может только владелец.
@MainActor
final class SystemDockTiles: ObservableObject {
    private static let settingsKey = "systemDockTiles"
    private static let stampName = "stamp"

    @Published private(set) var settings = SystemDockTileSettings()
    /// Что не получилось в последний раз — показывается в окне программы.
    @Published private(set) var failure: String?
    private var groups: [DockGroup] = []
    private var pending: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private let root = URL(fileURLWithPath: Paths.supportDir + "/tiles")
    private let main = Bundle.main.bundleIdentifier ?? "dev.topbar.app"
    private let program = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(SystemDockTile.executableName)

    init() {
        settings = UserDefaults.standard.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(SystemDockTileSettings.self, from: $0) } ?? SystemDockTileSettings()
    }

    func setTimer(_ on: Bool) {
        settings.isTimerOn = on
        save()
        apply(after: 0)
    }

    func setGroup(_ id: String, _ on: Bool) {
        if on { settings.groupIds.insert(id) } else { settings.groupIds.remove(id) }
        save()
        apply(after: 0)
    }

    /// Профили изменились. Название набирают по буквам, поэтому значки пересобираются, когда правки утихли.
    func update(groups new: [DockGroup]) {
        guard new != groups else { return }
        let isFirst = groups.isEmpty && pending == nil && work == nil
        groups = new
        apply(after: isFirst ? 0 : 1.5)
    }

    func start() { apply(after: 0) }

    func stop() {
        pending?.cancel()
        work?.cancel()
        running(prefix: SystemDockTile.identifierPrefix(main: main)).forEach { $0.terminate() }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey)
    }

    /// Проходы идут строго по очереди: два одновременных запустили бы значок дважды.
    private func apply(after delay: Double) {
        pending?.cancel()
        pending = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            let previous = work
            work = Task {
                await previous?.value
                await reconcile()
            }
        }
    }

    private func reconcile() async {
        let wanted = SystemDockTile.wanted(settings, groups: groups)
        let stored = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        var problem: String?
        for id in stored where !wanted.contains(where: { $0.id == id }) {
            await quit(SystemDockTile.bundleIdentifier(main: main, id: id))
        }
        for id in SystemDockTile.orphans(stored, groups: groups) {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(id))
        }
        for tile in wanted {
            do {
                try await run(tile)
            } catch {
                problem = "Значок «\(tile.config.name)» не запустился: \(error.localizedDescription)"
            }
        }
        failure = problem
    }

    private func run(_ tile: SystemDockTile) async throws {
        guard let program else { return }
        let files = FileManager.default
        let folder = root.appendingPathComponent(tile.id)
        let bundle = folder.appendingPathComponent(tile.appName)
        let identifier = tile.bundleIdentifier(main: main)
        let attributes = try files.attributesOfItem(atPath: program.path)
        let version = "\(attributes[.size] ?? 0) \((attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        let stamp = tile.stamp(program: version)
        let stampFile = folder.appendingPathComponent(Self.stampName)
        if (try? String(contentsOf: stampFile, encoding: .utf8)) != stamp || !files.fileExists(atPath: bundle.path) {
            await quit(identifier)
            try build(tile, in: folder, program: program)
            try stamp.write(to: stampFile, atomically: true, encoding: .utf8)
        }
        guard running(identifier).isEmpty else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: bundle, configuration: configuration)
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
