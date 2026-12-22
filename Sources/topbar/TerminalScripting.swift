import AppKit
import TopbarCore

/// Разрешение «Автоматизация» на управление терминалом, по приложениям. Спрашиваем и проверяем не на главном потоке: окно
/// запроса системы иначе заморозило бы остров до ответа владельца. Пока доступа нет, всё работает по приложению, а не по
/// вкладке терминала.
final class AutomationAccess: @unchecked Sendable {
    static let shared = AutomationAccess()
    private let lock = NSLock()
    private var granted: Set<String> = []
    private var asked: Set<String> = []
    private var lastCheck: [String: Date] = [:]

    func isGranted(_ bundleId: String) -> Bool { lock.lock(); defer { lock.unlock() }; return granted.contains(bundleId) }

    /// Узнать состояние разрешения; `ask` — показать системный запрос (один раз за запуск на приложение). Частые проверки
    /// (идут на каждое событие и раз в секунду из окна настройки) схлопываются: не чаще раза в две секунды, но первый запрос
    /// разрешения не теряется. Незапущенное приложение пропускаем: система ответить не может, и «спрашивали» не считается.
    func refresh(_ bundleId: String, ask: Bool) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty else { return }
        lock.lock()
        let now = Date()
        let willAsk = ask && !asked.contains(bundleId)
        if !willAsk, let last = lastCheck[bundleId], now.timeIntervalSince(last) < 2 { lock.unlock(); return }
        lastCheck[bundleId] = now
        if willAsk { asked.insert(bundleId) }
        lock.unlock()
        DispatchQueue.global(qos: .utility).async { [self] in
            let target = NSAppleEventDescriptor(bundleIdentifier: bundleId)
            let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, willAsk)
            lock.lock()
            if status == noErr { granted.insert(bundleId) } else { granted.remove(bundleId) }
            lock.unlock()
        }
    }
}

/// Управление терминалами через их AppleScript-словарь: какая вкладка в фокусе и как перенести владельца к вкладке сессии.
/// Умеют Ghostty, cmux, Terminal и iTerm2; у остальных приложение просто выходит вперёд. Нужен доступ «Автоматизация» (система
/// спросит один раз на приложение). Терминал не запускаем: если он закрыт, не делаем ничего.
@MainActor
enum TerminalScripting {
    struct Driver {
        let name: String
        /// Строка AppleScript: ключ вкладки в фокусе (`TerminalTab`).
        let focusedScript: String
        /// Строка AppleScript: выбрать вкладку с этим ключом и вернуть "ok", если нашли.
        let focusScript: (_ key: String) -> String
        /// Строка AppleScript: закрыть вкладку (или часть окна) с этим ключом и вернуть "ok"; nil — закрывать не умеем.
        var closeScript: ((_ key: String) -> String)? = nil
    }

    static let ghostty = "com.mitchellh.ghostty"

    static let drivers: [String: Driver] = [
        ghostty: Driver(
            name: "Ghostty",
            focusedScript: "tell application \"Ghostty\" to get tty of focused terminal of selected tab of front window",
            // Сначала выбрать вкладку, потом focus: один focus по невыбранной вкладке окна с другого стола не переводил на тот
            // стол, а видимое окно при этом теряло фокус (замер 2026-11-26, Ghostty 1.4.0).
            focusScript: { device in """
                tell application "Ghostty"
                    set matches to (every terminal whose tty is "\(device)")
                    if (count of matches) is 0 then return "none"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if (count of (terminals of t whose tty is "\(device)")) > 0 then
                                select tab t
                                focus (item 1 of matches)
                                return "ok"
                            end if
                        end repeat
                    end repeat
                    focus (item 1 of matches)
                    return "ok"
                end tell
                """ },
            closeScript: { device in """
                tell application "Ghostty"
                    set matches to (every terminal whose tty is "\(device)")
                    if (count of matches) > 0 then
                        close (item 1 of matches)
                        return "ok"
                    end if
                    return "none"
                end tell
                """ }),
        // cmux: `tab` в словаре — это workspace с несколькими терминалами, поэтому закрывается только `terminal`. Окна и
        // workspace берём по номерам: ссылки из `repeat with w in windows` cmux не разрешает (замер 0.65.2, 2026-12-22).
        TerminalHost.cmux: Driver(
            name: "cmux",
            focusedScript: """
                tell application id "com.cmuxterm.app"
                    set focusedOne to focused terminal of selected tab of front window
                    if focusedOne is missing value then return "none"
                    return id of focusedOne
                end tell
                """,
            focusScript: { surface in """
                tell application id "com.cmuxterm.app"
                    repeat with wi from 1 to (count of windows)
                        repeat with ti from 1 to (count of tabs of window wi)
                            if (count of (terminals of tab ti of window wi whose id is "\(surface)")) > 0 then
                                set windowId to id of window wi
                                select tab (tab ti of window wi)
                                focus (terminal id "\(surface)")
                                activate window (window id windowId)
                                return "ok"
                            end if
                        end repeat
                    end repeat
                    return "none"
                end tell
                """ },
            closeScript: { surface in """
                tell application id "com.cmuxterm.app"
                    if (count of (terminals whose id is "\(surface)")) is 0 then return "none"
                    close (terminal id "\(surface)")
                    return "ok"
                end tell
                """ }),
        "com.apple.Terminal": Driver(
            name: "Terminal",
            focusedScript: "tell application id \"com.apple.Terminal\" to get tty of selected tab of front window",
            // Вкладка без процессов — оставшаяся после выхода оболочки: она помнит прежний tty, а его уже получила новая
            // вкладка с сессией. Такие пропускаем, иначе переход приводил в мёртвую вкладку (замер 2026-11-12).
            // `frontmost`, а не `index`: `index` только переставляет окно, и когда обычное окно делило стол с полноэкранным,
            // клавиатура оставалась в прежнем (замер 2026-11-26).
            // Каждое окно — в своём `try`: у Terminal бывает окно без имени, на котором `tabs` отдаёт ошибку -10000, и перебор
            // обрывался на нём, не дойдя до вкладки (замер на Terminal 455.1, 2026-11-26). Истёкшее ожидание (-1712) не глотаем:
            // иначе зависший терминал стоил бы двух секунд на каждое окно.
            focusScript: { device in """
                tell application id "com.apple.Terminal"
                    repeat with w in windows
                        try
                            repeat with t in tabs of w
                                if tty of t is "\(device)" and (count of (processes of t)) > 0 then
                                    if miniaturized of w then set miniaturized of w to false
                                    set selected tab of w to t
                                    set frontmost of w to true
                                    return "ok"
                                end if
                            end repeat
                        on error number errorNumber
                            if errorNumber is -1712 then error number errorNumber
                        end try
                    end repeat
                    return "none"
                end tell
                """ },
            // Каждая вкладка Terminal в словаре — отдельное окно с одной вкладкой; закрываем, только если так и есть, чтобы не
            // закрыть заодно соседние вкладки.
            closeScript: { device in """
                tell application id "com.apple.Terminal"
                    repeat with w in windows
                        try
                            repeat with t in tabs of w
                                if tty of t is "\(device)" and (count of (processes of t)) > 0 then
                                    if (count of tabs of w) is not 1 then return "none"
                                    close w
                                    return "ok"
                                end if
                            end repeat
                        on error number errorNumber
                            if errorNumber is -1712 then error number errorNumber
                        end try
                    end repeat
                    return "none"
                end tell
                """ }),
        "com.googlecode.iterm2": Driver(
            name: "iTerm2",
            focusedScript: "tell application id \"com.googlecode.iterm2\" to get tty of current session of current tab of current window",
            focusScript: { device in """
                tell application id "com.googlecode.iterm2"
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if tty of s is "\(device)" then
                                    select w
                                    select t
                                    select s
                                    return "ok"
                                end if
                            end repeat
                        end repeat
                    end repeat
                    return "none"
                end tell
                """ }),
    ]

    /// Ответ о вкладке в фокусе: значение и до какого времени ему верить (ошибку помним дольше, чтобы не мучить зависший терминал).
    private static var cachedKey: [String: (value: String?, until: Date)] = [:]
    private static var compiled: [String: NSAppleScript] = [:]

    /// Скрипт с предельным временем ожидания: зависший терминал задерживает приложение не дольше двух секунд.
    private static func guarded(_ body: String) -> String { "with timeout of 2 seconds\n\(body)\nend timeout" }

    static func supports(_ bundleId: String?) -> Bool { bundleId.map { drivers[$0] != nil } ?? false }

    static func isRunning(_ bundleId: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty
    }

    /// Ключ вкладки в фокусе (`TerminalTab`); ответ кэшируется на полсекунды, чтобы не гонять AppleScript на каждое событие.
    static func focusedKey(bundleId: String) -> String? {
        guard let driver = drivers[bundleId], isRunning(bundleId), AutomationAccess.shared.isGranted(bundleId) else { return nil }
        if let cached = cachedKey[bundleId], Date() < cached.until { return cached.value }
        let script = compiled[bundleId] ?? NSAppleScript(source: guarded(driver.focusedScript))
        compiled[bundleId] = script
        var error: NSDictionary?
        let value = script?.executeAndReturnError(&error).stringValue
        if let error { logFailure(bundleId: bundleId, error: error) }
        cachedKey[bundleId] = error == nil ? (value, Date().addingTimeInterval(0.5)) : (nil, Date().addingTimeInterval(5))
        return cachedKey[bundleId]?.value
    }

    /// Перенести во вкладку с этим ключом (`TerminalTab`): вкладка выбирается, окно выходит вперёд. false — не нашли или нет
    /// доступа.
    @discardableResult
    static func focus(bundleId: String, key: String) -> Bool {
        guard let driver = drivers[bundleId] else { return false }
        return run(driver.focusScript, bundleId: bundleId, key: key)
    }

    /// Умеем закрыть вкладку этого терминала: есть скрипт, терминал запущен, доступ «Автоматизация» дан.
    static func canClose(_ bundleId: String) -> Bool {
        drivers[bundleId]?.closeScript != nil && isRunning(bundleId) && AutomationAccess.shared.isGranted(bundleId)
    }

    /// Закрыть вкладку с этим ключом. false — не умеем, не нашли или нет доступа.
    @discardableResult
    static func close(bundleId: String, key: String) -> Bool {
        guard let script = drivers[bundleId]?.closeScript else { return false }
        return run(script, bundleId: bundleId, key: key)
    }

    private static func run(_ script: (String) -> String, bundleId: String, key: String) -> Bool {
        guard isRunning(bundleId), AutomationAccess.shared.isGranted(bundleId) else { return false }
        var error: NSDictionary?
        let result = NSAppleScript(source: guarded(script(key)))?.executeAndReturnError(&error).stringValue
        cachedKey[bundleId] = nil
        if let error { logFailure(bundleId: bundleId, error: error) }
        return error == nil && result == "ok"
    }

    /// Без этой строки сломанный скрипт выглядит так же, как «приложение просто вышло вперёд».
    private static func logFailure(bundleId: String, error: NSDictionary) {
        NSLog("topbar: скрипт терминала %@ не выполнен, ошибка %@", bundleId, "\(error[NSAppleScript.errorNumber] ?? "?")")
    }
}
