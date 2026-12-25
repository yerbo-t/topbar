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
        /// Папки, которые показаны владельцу: чистятся только они.
        var caches: [Cleanup.Cache] = []
        var hasPnpm = false
        var containers: [String] = []
        /// Что проверить не удалось: пустая строка списка выглядела бы как «нечего чистить».
        var notes: [String] = []
    }

    struct Summary: Equatable {
        var memory: UInt64
        var disk: Int64
        var problems: [String]
    }

    enum State: Equatable {
        case closed, scanning
        case failed(String)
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
    private var confirmedAt = Date.distantPast
    private var generation = 0
    /// Сессии на сейчас: те, что работают или ждут, и всё их хозяйство не трогаем.
    private var sessions: () -> Sessions = { Sessions() }

    struct Sessions: Sendable {
        var idle: [(pid: Int32, title: String)] = []
        var busy: Set<Int32> = []
    }

    func open(sessions: @escaping () -> Sessions) {
        guard state == .closed else { return }
        self.sessions = sessions
        state = .scanning
        generation += 1
        let mine = generation, now = sessions()
        Task {
            let found = await Self.scan(sessions: now)
            guard state == .scanning, generation == mine else { return }
            guard let found else { state = .failed("Не удалось прочитать список процессов."); return }
            // Контейнеры не отмечены: удаление необратимо.
            selected = Set(found.groups.filter { $0.kind.isSelectedByDefault }.map { .processes($0.kind) })
            if found.cacheBytes > 0 { selected.insert(.caches) }
            if found.hasPnpm { selected.insert(.pnpm) }
            isConfirming = false
            state = .found(found)
        }
    }

    func close() {
        // Уборку, которая идёт, не бросаем: итог нужен.
        guard state != .cleaning else { return }
        state = .closed
        isConfirming = false
    }

    /// Остров свернулся: старый список и «нажато один раз» не должны дожидаться владельца. Итог остаётся.
    func islandClosed() {
        if case .done = state { return }
        if state != .closed { close() }
    }

    func toggle(_ item: Item) {
        if selected.remove(item) == nil { selected.insert(item) }
        isConfirming = false
    }

    func clean() {
        guard case .found(let found) = state, !selected.isEmpty else { return }
        guard isConfirming else {
            isConfirming = true
            confirmedAt = Date()
            let stamp = confirmedAt
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if confirmedAt == stamp { isConfirming = false }
            }
            return
        }
        // Двойной щелчок не считается вторым нажатием.
        guard Date().timeIntervalSince(confirmedAt) > 0.7 else { return }
        isConfirming = false
        state = .cleaning
        let chosen = selected, now = sessions()
        Task {
            let summary = await Self.execute(found: found, chosen: chosen, sessions: now)
            state = .done(summary)
        }
    }

    // MARK: вне главного потока

    private nonisolated static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    private nonisolated static func processList() async -> [Cleanup.Process]? {
        // Время берём до запуска: `ps` считает возраст на своём старте, а на забитой машине идёт долго.
        let asked = Date().timeIntervalSince1970
        let result = await run("/bin/ps", ["-A", "-o", "pid=,ppid=,uid=,etime=,command="])
        let list = Cleanup.processes(ps: result.output, now: asked)
        return result.status == 0 && !list.isEmpty ? list : nil
    }

    private nonisolated static func memoryList() async -> [Int32: UInt64] {
        Cleanup.memory(top: await run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]).output)
    }

    private nonisolated static func groups(_ processes: [Cleanup.Process], _ sessions: Sessions) -> [Cleanup.Group] {
        Cleanup.groups(processes, uid: getuid(), own: ProcessInfo.processInfo.processIdentifier,
                       idle: Set(sessions.idle.map(\.pid)), busy: sessions.busy)
    }

    private nonisolated static func scan(sessions: Sessions) async -> Findings? {
        let memory = await memoryList()
        guard let processes = await processList() else { return nil }
        var found = Findings()
        found.groups = groups(processes, sessions)
        for group in found.groups { found.groupBytes[group.kind] = group.processes.reduce(0) { $0 + (memory[$1.pid] ?? 0) } }
        found.sessions = sessions.idle.compactMap { session in
            guard let process = processes.first(where: { $0.pid == session.pid && $0.uid == getuid() }),
                  process.age >= Cleanup.sessionAge else { return nil }
            return Session(process: process, title: session.title, bytes: memory[session.pid] ?? 0)
        }
        for cache in Cleanup.caches {
            let size = await folderSize(home.appendingPathComponent(cache.path))
            if size > 1_048_576 {
                found.cacheBytes += size
                found.caches.append(cache)
            }
        }
        let shell = await shellEnvironment.get()
        if !shell.isAnswered { found.notes.append("Оболочка не ответила — pnpm и Docker искал только в обычных местах.") }
        let environment = shell.environment
        // `which`, а не `pnpm --version`: заглушка corepack начала бы скачивать pnpm прямо при открытии списка.
        found.hasPnpm = await tool("which", ["pnpm"], environment).status == 0
        let stopped = await tool("docker", ["ps", "-aq", "--filter", "status=exited", "--filter", "status=created"], environment)
        // 127 — программы нет вовсе, говорить не о чем.
        if stopped.status != 0, stopped.status != 127 { found.notes.append("Docker не отвечает — контейнеры не проверял.") }
        let ids = stopped.output.split(whereSeparator: \.isNewline).filter { $0.allSatisfy(\.isHexDigit) }
        if stopped.status == 0, !ids.isEmpty {
            let details = await inspect(ids.map(String.init), environment)
            found.containers = Cleanup.staleContainers(inspect: details.output, now: Date())
        }
        return found
    }

    private nonisolated static func execute(found: Findings, chosen: Set<Item>, sessions: Sessions) async -> Summary {
        var problems: [String] = []
        let freeBefore = freeSpace()
        let memory = await memoryList()
        var freed: UInt64 = 0
        // Список заново: пока владелец читал, сессия могла взяться за дело, а номер процесса — достаться другому.
        if let now = await processList() {
            let kinds = Set(chosen.compactMap { if case .processes(let kind) = $0 { kind } else { nil } })
            var wanted = Cleanup.stillWanted(found.groups, fresh: groups(now, sessions), chosen: kinds)
            let idle = Set(sessions.idle.map(\.pid))
            wanted += found.sessions.filter { chosen.contains(.session($0.id)) && idle.contains($0.id) }.map(\.process)
            let skipped = found.sessions.filter { chosen.contains(.session($0.id)) && !idle.contains($0.id) }.count
            if skipped > 0 { problems.append("Сессий снова в работе, не тронуты: \(skipped)") }
            let alive = wanted.filter { target in now.contains { Cleanup.isSame(target, $0) } }
            for target in alive where kill(target.pid, SIGTERM) != 0 && errno != ESRCH {
                problems.append("Нет прав закрыть процесс \(target.pid)")
            }
            if !alive.isEmpty { try? await Task.sleep(nanoseconds: 4_000_000_000) }
            if let left = await processList() {
                let stayed = alive.filter { target in left.contains { Cleanup.isSame(target, $0) } }
                if !stayed.isEmpty { problems.append("Не закрылось процессов: \(stayed.count)") }
                freed = alive.filter { !stayed.contains($0) }.reduce(0) { $0 + (memory[$1.pid] ?? 0) }
            } else {
                problems.append("Не удалось проверить, закрылись ли процессы")
            }
        } else {
            problems.append("Не удалось прочитать список процессов — их не трогал")
        }

        if chosen.contains(.caches) {
            // Кто сейчас работает из папки кеша (скрытый браузер идущей проверки) или обновляется из неё.
            let commands = await processList()?.map(\.command)
            let running = await MainActor.run { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) }
            for cache in found.caches {
                let name = cache.name, url = home.appendingPathComponent(cache.path)
                let isUsed = commands.map { list in
                    list.contains { $0.contains(url.path + "/") || (cache.path.hasSuffix("ShipIt") && $0.contains("/ShipIt")) }
                } ?? true
                if isUsed || cache.apps.contains(where: running.contains) {
                    problems.append("Кеш \(name) не тронут: им пользуется открытая программа, закройте её и повторите")
                } else if !empty(url) {
                    problems.append("Не всё удалилось в \(name)")
                }
            }
        }
        let needsTools = chosen.contains(.pnpm) || chosen.contains(.containers)
        let environment = needsTools ? await shellEnvironment.get().environment : [:]
        if chosen.contains(.pnpm), await tool("pnpm", ["store", "prune"], environment, limit: 300).status != 0 { problems.append("pnpm store prune не выполнился") }
        // Поимённо и без `-f` и `-v`: запущенный снова Docker не отдаст, тома остаются.
        if chosen.contains(.containers), !found.containers.isEmpty {
            // Пока владелец читал, контейнер могли поднять и остановить снова — спрашиваем ещё раз.
            let details = await inspect(found.containers, environment)
            let stale = Cleanup.staleContainers(inspect: details.output, now: Date())
            if !stale.isEmpty, await tool("docker", ["rm"] + stale, environment, limit: 300).status != 0 {
                problems.append("Не все контейнеры удалились")
            }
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

    /// Окружение, каким его видит владелец в терминале: у приложения из Finder нет `PATH`, а `pnpm` и `docker` часто прописаны
    /// в `.zshrc`, поэтому оболочка запускается интерактивной. Запоминается: каждый запуск выполняет весь `.zshrc`.
    private actor ShellEnvironment {
        private var known: [String: String]?

        /// `isAnswered` — оболочка ответила; иначе только обычные места, и в следующий раз спросим снова.
        func get() async -> (environment: [String: String], isAnswered: Bool) {
            if let known { return (known, true) }
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            let answer = await run(shell, ["-ilc", "/usr/bin/env"], limit: 15)
            let result = Cleanup.toolEnvironment(env: answer.output, home: home.path)
            if answer.status == 0 { known = result }
            return (result, answer.status == 0)
        }
    }

    private nonisolated static let shellEnvironment = ShellEnvironment()

    private nonisolated static func tool(_ name: String, _ arguments: [String], _ environment: [String: String],
                                         limit: Int = 30) async -> (status: Int32, output: String) {
        await run("/usr/bin/env", [name] + arguments, extra: environment, limit: limit)
    }

    private nonisolated static func inspect(_ ids: [String], _ environment: [String: String]) async -> (status: Int32, output: String) {
        await tool("docker", ["inspect", "-f", "{{.Id}} {{.State.FinishedAt}} {{.Created}}"] + ids, environment)
    }

    /// Ответ пишется во временный файл, а не в канал: канал держал бы и запущенный в фоне внук, и чтение не кончилось бы.
    private nonisolated static func run(_ program: String, _ arguments: [String], extra: [String: String] = [:], limit: Int = 30) async -> (status: Int32, output: String) {
        await Task.detached(priority: .utility) {
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("topbar-clean-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: out) }
            guard FileManager.default.createFile(atPath: out.path, contents: nil), let file = try? FileHandle(forWritingTo: out) else {
                return (Int32(-1), "")
            }
            let process = Foundation.Process()
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["LC_ALL"] = "en_US.UTF-8"
            environment.merge(extra) { _, new in new }
            process.environment = environment
            // У приложения из Finder рабочая папка — корень, а он только для чтения: `pnpm` пытался писать прямо туда.
            process.currentDirectoryURL = home
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = file
            process.standardError = FileHandle.nullDevice
            let exited = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in exited.signal() }
            guard (try? process.run()) != nil else { return (Int32(-1), "") }
            if exited.wait(timeout: .now() + .seconds(limit)) == .timedOut {
                process.terminate()
                if exited.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
                return (Int32(-1), "")
            }
            let data = (try? Data(contentsOf: out)) ?? Data()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }
}
