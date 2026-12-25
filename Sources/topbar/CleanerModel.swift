import AppKit
import TopbarCore

/// Ищет забытое и убирает отмеченное владельцем. Ничего не делает без его нажатия.
@MainActor
final class CleanerModel: ObservableObject {
    struct Session: Identifiable, Equatable {
        var process: Cleanup.Process
        var title: String
        var bytes: UInt64
        var id: Int32 { process.pid }
    }

    struct Findings: Equatable {
        var groups: [Cleanup.Group] = []
        var groupBytes: [Cleanup.Kind: UInt64] = [:]
        var sessions: [Session] = []
        var cacheBytes: UInt64 = 0
        var cacheNames: [String] = []
        var hasPnpm = false
        var containers = 0
    }

    struct Summary: Equatable {
        var memory: UInt64
        var disk: Int64
        var problems: [String]
    }

    enum State: Equatable {
        case closed, scanning
        case found(Findings)
        case cleaning
        case done(Summary)
    }

    enum Item: Hashable {
        case processes(Cleanup.Kind)
        case session(Int32)
        case caches, pnpm, containers
    }

    @Published private(set) var state = State.closed
    @Published private(set) var selected: Set<Item> = []
    /// «Освободить» нажато один раз: второе нажатие выполняет.
    @Published private(set) var isConfirming = false

    func open(sessions: [(pid: Int32, title: String)]) {
        guard state == .closed else { return }
        state = .scanning
        Task {
            let found = await Self.scan(sessions: sessions)
            guard state == .scanning else { return }
            selected = Set(found.groups.filter { $0.kind.isSelectedByDefault }.map { .processes($0.kind) })
            if found.cacheBytes > 0 { selected.insert(.caches) }
            if found.hasPnpm { selected.insert(.pnpm) }
            if found.containers > 0 { selected.insert(.containers) }
            isConfirming = false
            state = .found(found)
        }
    }

    func close() {
        // Уборку, которая идёт, не бросаем: итог нужен.
        guard state != .cleaning else { return }
        state = .closed
    }

    func toggle(_ item: Item) {
        if selected.remove(item) == nil { selected.insert(item) }
        isConfirming = false
    }

    func clean() {
        guard case .found(let found) = state, !selected.isEmpty else { return }
        guard isConfirming else { isConfirming = true; return }
        isConfirming = false
        state = .cleaning
        let chosen = selected
        var targets: [Cleanup.Process] = found.groups.filter { chosen.contains(.processes($0.kind)) }.flatMap(\.processes)
        targets += found.sessions.filter { chosen.contains(.session($0.id)) }.map(\.process)
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        Task {
            let summary = await Self.execute(targets: targets, chosen: chosen, running: running)
            state = .done(summary)
        }
    }

    // MARK: вне главного потока

    private nonisolated static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    private nonisolated static func processList() async -> [Cleanup.Process] {
        Cleanup.processes(ps: await run("/bin/ps", ["-A", "-o", "pid=,ppid=,uid=,etime=,command="]).output)
    }

    private nonisolated static func scan(sessions: [(pid: Int32, title: String)]) async -> Findings {
        let processes = await processList()
        let memory = Cleanup.memory(top: await run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]).output)
        var found = Findings()
        found.groups = Cleanup.groups(processes, uid: getuid(), own: ProcessInfo.processInfo.processIdentifier)
        for group in found.groups { found.groupBytes[group.kind] = group.processes.reduce(0) { $0 + (memory[$1.pid] ?? 0) } }
        found.sessions = sessions.compactMap { session in
            guard let process = processes.first(where: { $0.pid == session.pid && $0.uid == getuid() }),
                  process.age >= Cleanup.sessionAge else { return nil }
            return Session(process: process, title: session.title, bytes: memory[session.pid] ?? 0)
        }
        for cache in Cleanup.caches {
            let size = await folderSize(home.appendingPathComponent(cache.path))
            if size > 1_048_576 {
                found.cacheBytes += size
                found.cacheNames.append((cache.path as NSString).lastPathComponent)
            }
        }
        found.hasPnpm = await shell("command -v pnpm").status == 0
        let stopped = await shell("docker ps -aq --filter status=exited --filter status=created")
        if stopped.status == 0 { found.containers = stopped.output.split(whereSeparator: \.isNewline).count }
        return found
    }

    private nonisolated static func execute(targets: [Cleanup.Process], chosen: Set<Item>, running: Set<String>) async -> Summary {
        var problems: [String] = []
        let freeBefore = freeSpace()
        // Список заново: пока владелец читал, номер процесса мог достаться другому.
        let now = await processList()
        let alive = targets.filter { target in now.contains { Cleanup.isSame(target, $0) } }
        let memory = Cleanup.memory(top: await run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]).output)
        for target in alive where kill(target.pid, SIGTERM) != 0 && errno != ESRCH {
            problems.append("Нет прав закрыть процесс \(target.pid)")
        }
        if !alive.isEmpty { try? await Task.sleep(nanoseconds: 4_000_000_000) }
        let left = await processList()
        let stayed = alive.filter { target in left.contains { Cleanup.isSame(target, $0) } }
        if !stayed.isEmpty { problems.append("Не закрылось процессов: \(stayed.count)") }
        let freed = alive.filter { target in !stayed.contains(target) }.reduce(UInt64(0)) { $0 + (memory[$1.pid] ?? 0) }

        if chosen.contains(.caches) {
            for cache in Cleanup.caches {
                if cache.apps.contains(where: running.contains) {
                    problems.append("Пропущен кеш \((cache.path as NSString).lastPathComponent): программа запущена")
                } else if !empty(home.appendingPathComponent(cache.path)) {
                    problems.append("Не всё удалилось в \((cache.path as NSString).lastPathComponent)")
                }
            }
        }
        if chosen.contains(.pnpm), await shell("pnpm store prune", limit: 300).status != 0 { problems.append("pnpm store prune не выполнился") }
        // Только старше суток: свежеостановленный контейнер с безымянным томом ещё могут поднять.
        if chosen.contains(.containers), await shell("docker container prune -f --filter until=24h", limit: 300).status != 0 {
            problems.append("Контейнеры не удалились")
        }
        return Summary(memory: freed, disk: freeSpace() - freeBefore, problems: problems)
    }

    private nonisolated static func freeSpace() -> Int64 {
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }

    private nonisolated static func folderSize(_ url: URL) async -> UInt64 {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let out = await run("/usr/bin/du", ["-skx", url.path], limit: 120).output
        return (out.split(whereSeparator: \.isWhitespace).first.flatMap { UInt64($0) } ?? 0) * 1024
    }

    /// Удаляет содержимое папки, саму оставляет. Ссылка вместо папки — не трогаем: она может вести куда угодно.
    private nonisolated static func empty(_ url: URL) -> Bool {
        let files = FileManager.default
        guard let type = try? files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType else { return true }
        guard type == .typeDirectory, let children = try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return false }
        var isClean = true
        // `removeItem` удаляет саму ссылку, а не то, на что она указывает.
        for child in children where (try? files.removeItem(at: child)) == nil { isClean = false }
        return isClean
    }

    private nonisolated static func shell(_ command: String, limit: Int = 30) async -> (status: Int32, output: String) {
        // Через оболочку: у приложения из Finder нет путей Homebrew и pnpm.
        await run("/bin/zsh", ["-lc", command], limit: limit)
    }

    private nonisolated static func run(_ path: String, _ arguments: [String], limit: Int = 30) async -> (status: Int32, output: String) {
        await Task.detached(priority: .utility) {
            let process = Foundation.Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["LC_ALL"] = "en_US.UTF-8"
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return (Int32(-1), "") }
            let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(limit), execute: timer)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timer.cancel()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }
}
