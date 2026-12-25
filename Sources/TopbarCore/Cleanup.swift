import Foundation

/// Что чистильщик считает забытым и что ему можно трогать. Только разбор и правила: сами сигналы и удаление — в приложении.
public enum Cleanup {
    public struct Process: Equatable, Sendable {
        public var pid: Int32
        public var parent: Int32
        public var uid: UInt32
        /// Сколько секунд работает.
        public var age: Int
        public var command: String
        /// Когда запущен, секунды от 1970: по нему отличаем процесс от нового с тем же номером.
        public var started: Double
        public init(pid: Int32, parent: Int32, uid: UInt32, age: Int, command: String, started: Double = 0) {
            (self.pid, self.parent, self.uid, self.age, self.command, self.started) = (pid, parent, uid, age, command, started)
        }
    }

    public enum Kind: String, CaseIterable, Sendable {
        case typeCheck, typeCheckLive, headlessBrowser, devServer

        public var title: String {
            switch self {
            case .typeCheck: return "Проверки TypeScript"
            case .typeCheckLive: return "TypeScript открытых сессий"
            case .headlessBrowser: return "Скрытые браузеры"
            case .devServer: return "Dev-серверы"
            }
        }

        /// Dev-сервер и проверки типов открытых сессий могут быть нужны прямо сейчас — их отмечает владелец.
        public var isSelectedByDefault: Bool { self != .devServer && self != .typeCheckLive }
    }

    /// Найденное одного вида: процессы вместе с теми, кого они запустили.
    public struct Group: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var processes: [Process]
        /// Сколько отдельных запусков.
        public var count: Int
        public var oldestAge: Int
        public var id: Kind { kind }
    }

    /// Скрытый браузер моложе — возможно, идёт проверка.
    public static let browserAge = 30 * 60
    /// Сессия Claude моложе суток не считается старой.
    public static let sessionAge = 24 * 3600

    /// Разбор `ps -A -o pid=,ppid=,uid=,etime=,command=`.
    public static func processes(ps output: String, now: Double) -> [Process] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = Int32(f[0]), let parent = Int32(f[1]), let uid = UInt32(f[2]), let age = seconds(f[3]) else { return nil }
            return Process(pid: pid, parent: parent, uid: uid, age: age, command: String(f[4]), started: now - Double(age))
        }
    }

    /// `etime`: `[[дни-]часы:]минуты:секунды`.
    static func seconds(_ etime: Substring) -> Int? {
        let days = etime.split(separator: "-")
        guard let clock = days.last else { return nil }
        let parts = clock.split(separator: ":").map { Int($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil), let day = days.count == 2 ? Int(days[0]) : 0 else { return nil }
        return day * 86400 + parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    /// Разбор `top -l 1 -stats pid,mem`: сколько памяти держит процесс, вместе с выгруженным на диск, в байтах.
    public static func memory(top output: String) -> [Int32: UInt64] {
        var result: [Int32: UInt64] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: " ")
            guard f.count == 2, let pid = Int32(f[0]) else { continue }
            let text = f[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            let units: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824]
            guard let unit = text.last.flatMap({ units[$0] }), let value = Double(text.dropLast()), value >= 0, value < 1e9 else { continue }
            result[pid] = UInt64(value * unit)
        }
        return result
    }

    /// Вид забытого по команде процесса; nil — не трогаем.
    static func kind(of process: Process) -> Kind? {
        let words = process.command.split(separator: " ").map(String.init)
        guard let program = words.first else { return nil }
        let name = (program as NSString).lastPathComponent
        // Путь к браузеру содержит пробелы редко: playwright кладёт его в Caches.
        if name == "chrome-headless-shell" { return .headlessBrowser }
        guard name == "node" else { return nil }
        let script = words.dropFirst().first { !$0.hasPrefix("-") }.map { ($0 as NSString).lastPathComponent } ?? ""
        if script == "typescript-language-server" || script == "tsserver.js" { return .typeCheck }
        if script == "next" && words.contains("dev") { return .devServer }
        // `vite build` и `preview` — не dev-сервер.
        if (script == "vite" || script == "vite.js"), !words.contains("build"), !words.contains("preview") { return .devServer }
        return nil
    }

    /// Claude Code среди процессов: по имени программы или пути версии.
    static func isClaude(_ process: Process) -> Bool {
        let program = String(process.command.split(separator: " ").first ?? "")
        return (program as NSString).lastPathComponent == "claude" || program.contains("/claude/versions/")
            || process.command.contains("claude-code/cli.js")
    }

    /// Забытые процессы по видам. `uid` — чей список: чужие и системные не трогаем. Всё, что запустил живой Claude, не забытое,
    /// кроме сессий из `idle` — про них точно известно, что они простаивают (`claude -p`, cron и ещё не присылавшие событий
    /// topbar не видит). `busy` — работающие и ждущие.
    public static func groups(_ processes: [Process], uid: UInt32, own: Int32, idle: Set<Int32> = [], busy: Set<Int32> = []) -> [Group] {
        let mine = processes.filter { $0.uid == uid && $0.pid > 1 && $0.pid != own }
        let parents = Dictionary(processes.map { ($0.pid, $0.parent) }) { a, _ in a }
        let claudes = Set(processes.filter(isClaude).map(\.pid))
        func isUnderBusy(_ process: Process) -> Bool {
            var pid = process.pid
            for _ in 0..<32 where pid > 1 {
                if busy.contains(pid) || (claudes.contains(pid) && !idle.contains(pid)) { return true }
                pid = parents[pid] ?? 0
            }
            return false
        }
        var kinds = Dictionary(mine.compactMap { p in kind(of: p).map { (p.pid, $0) } }) { a, _ in a }
        // `next-server` без `next dev` над ним — это `next start`, боевая сборка.
        // Осиротевший (`next dev` умер, родитель — система) тоже забытый.
        for process in mine where process.command.hasPrefix("next-server") && (kinds[process.parent] == .devServer || process.parent == 1) {
            kinds[process.pid] = .devServer
        }
        return Kind.allCases.compactMap { kind in
            // Проверки типов у открытых сессий — отдельной строкой (память держат они, а решает владелец); остальное, что
            // запустил живой Claude, не показывается вовсе.
            let members = mine.filter { process in
                kind == .typeCheckLive ? kinds[process.pid] == .typeCheck && isUnderBusy(process)
                    : kinds[process.pid] == kind && !isUnderBusy(process)
            }
            let ids = Set(members.map(\.pid))
            var roots = members.filter { !ids.contains($0.parent) }
            var found = members
            if kind == .headlessBrowser {
                // Молодой запуск — вместе со всеми его вкладками.
                roots = roots.filter { $0.age >= browserAge }
                let kept = Set(roots.map(\.pid))
                found = members.filter { kept.contains($0.pid) || kept.contains($0.parent) }
            }
            guard !found.isEmpty else { return nil }
            return Group(kind: kind, processes: found, count: roots.count, oldestAge: roots.map(\.age).max() ?? 0)
        }
    }

    /// Что из отмеченного всё ещё можно закрыть по свежему списку. Сессия, взявшаяся за работу, переносит свои проверки в
    /// `typeCheckLive` — без отметки той строки их не трогаем; освободившаяся переносит обратно, и это уже согласованное.
    public static func stillWanted(_ shown: [Group], fresh: [Group], chosen: Set<Kind>) -> [Process] {
        var allowed = chosen
        if chosen.contains(.typeCheckLive) { allowed.insert(.typeCheck) }
        let alive = Set(fresh.filter { allowed.contains($0.kind) }.flatMap(\.processes).map(\.pid))
        return shown.filter { chosen.contains($0.kind) }.flatMap(\.processes).filter { alive.contains($0.pid) }
    }

    /// Тот же процесс, что в списке: номер, команда и время запуска (номер мог достаться новому).
    public static func isSame(_ was: Process, _ now: Process) -> Bool {
        was.pid == now.pid && was.command == now.command && was.uid == now.uid && abs(was.started - now.started) < 3
    }

    /// Остановленные больше суток назад — по `docker inspect -f '{{.Id}} {{.State.FinishedAt}} {{.Created}}'`. У ни разу не
    /// запущенного времени остановки нет — берётся создание.
    public static func staleContainers(inspect output: String, now: Date) -> [String] {
        let format = ISO8601DateFormatter()
        func date(_ text: Substring) -> Date? {
            // Доли секунды у Docker — девять знаков, разбор их не берёт.
            format.date(from: String(text).replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression))
        }
        return output.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: " ")
            guard f.count == 3, f[0].allSatisfy(\.isHexDigit), let since = date(f[1].hasPrefix("0001-") ? f[2] : f[1]),
                  now.timeIntervalSince(since) > Double(sessionAge) else { return nil }
            return String(f[0])
        }
    }

    /// Папки кешей под домашней: содержимое пересоздаётся само. `apps` — пока такая программа запущена, её папку не трогаем.
    public struct Cache: Equatable, Sendable {
        /// Как назвать в списке: по имени папки «Profiles» или «com.operasoftware.Opera» не понять, что удаляется.
        public var name: String
        public var path: String
        public var apps: [String]
    }

    public static let caches: [Cache] = [
        // Браузеры. Safari здесь нет: его кеш система чужим программам не отдаёт.
        Cache(name: "Dia", path: "Library/Caches/Dia", apps: ["company.thebrowser.dia"]),
        Cache(name: "Chrome", path: "Library/Caches/Google/Chrome", apps: ["com.google.Chrome"]),
        Cache(name: "Firefox", path: "Library/Caches/Firefox/Profiles", apps: ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"]),
        Cache(name: "Edge", path: "Library/Caches/Microsoft Edge", apps: ["com.microsoft.edgemac"]),
        Cache(name: "Brave", path: "Library/Caches/BraveSoftware/Brave-Browser", apps: ["com.brave.Browser"]),
        Cache(name: "Arc", path: "Library/Caches/company.thebrowser.Browser", apps: ["company.thebrowser.Browser"]),
        Cache(name: "Arc", path: "Library/Caches/Arc", apps: ["company.thebrowser.Browser"]),
        Cache(name: "Яндекс Браузер", path: "Library/Caches/Yandex/YandexBrowser", apps: ["ru.yandex.desktop.yandex-browser"]),
        Cache(name: "Opera", path: "Library/Caches/com.operasoftware.Opera", apps: ["com.operasoftware.Opera"]),
        Cache(name: "Vivaldi", path: "Library/Caches/Vivaldi", apps: ["com.vivaldi.Vivaldi"]),
        // Обновления программ и пакеты.
        Cache(name: "обновление VS Code", path: "Library/Caches/com.microsoft.VSCode.ShipIt", apps: ["com.microsoft.VSCode"]),
        Cache(name: "Homebrew", path: "Library/Caches/Homebrew", apps: []),
        Cache(name: "обновление Lens", path: "Library/Caches/lens-desktop-updater", apps: ["com.electron.kontena-lens"]),
        Cache(name: "обновление Typeless", path: "Library/Caches/typeless-updater", apps: []),
        Cache(name: "npm", path: ".npm/_cacache", apps: []),
    ]

    /// Переменные, от которых зависит, с каким Docker и каким хранилищем pnpm работать.
    static let toolVariables = ["DOCKER_HOST", "DOCKER_CONTEXT", "PNPM_HOME", "XDG_DATA_HOME", "NPM_CONFIG_STORE_DIR"]

    /// Окружение для `pnpm` и `docker` из оболочки владельца (разбор вывода `env`). `PATH` дополняется обычными местами
    /// установки — на случай, если оболочка не ответила.
    public static func toolEnvironment(env output: String, home: String) -> [String: String] {
        var shell: [String: String] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            shell[String(line[..<equals])] = String(line[line.index(after: equals)...])
        }
        let usual = ["/opt/homebrew/bin", "/usr/local/bin", home + "/Library/pnpm", home + "/.local/share/pnpm", home + "/.volta/bin",
                     home + "/.docker/bin", home + "/.orbstack/bin", home + "/.rd/bin",
                     "/Applications/Docker.app/Contents/Resources/bin", "/usr/bin", "/bin"]
        var seen: Set<String> = []
        let path = ((shell["PATH"] ?? "").split(separator: ":").map(String.init) + usual)
            .filter { $0.hasPrefix("/") && seen.insert($0).inserted }
        var result = shell.filter { toolVariables.contains($0.key) && !$0.value.isEmpty }
        result["PATH"] = path.joined(separator: ":")
        return result
    }

    public static func sizeText(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 0.95 { return String(format: "%.1f", gb).replacingOccurrences(of: ".", with: ",") + " ГБ" }
        return "\(Int((Double(bytes) / 1_048_576).rounded())) МБ"
    }

    public static func ageText(_ seconds: Int) -> String {
        if seconds >= 86400 { return "\(seconds / 86400) дн" }
        return seconds >= 3600 ? "\(seconds / 3600) ч" : "\(max(1, seconds / 60)) мин"
    }
}
