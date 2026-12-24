import AppKit
import TopbarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hub: SessionHub!
    private var model: IslandViewModel!
    private var panel: IslandPanelController!
    private var menu: MenuController!
    private var dock: SystemDockController!
    private let system = SystemState()
    private let updater = AppUpdater()
    private let telemetry = Telemetry()
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--socket"), i + 1 < CommandLine.arguments.count {
            Paths.socketPathOverride = CommandLine.arguments[i + 1]
        }
        BridgeSync.syncIfNeeded()
        hub = SessionHub(socketPath: Paths.socketPath, callbackQueue: .main)
        model = IslandViewModel(hub: hub, system: system)
        panel = IslandPanelController(model: model)
        menu = MenuController()
        model.icons = menu.iconModel
        model.onEditPins = { [weak self] in self?.menu.showIconSettings() }
        menu.onPlayerToggle = { [weak self] on in self?.model.setPlayerEnabled(on) }
        menu.onClipboardToggle = { [weak self] on in self?.model.setClipboardEnabled(on) }
        menu.updater = updater
        menu.telemetry = telemetry

        do { try hub.start() } catch SocketError.alreadyRunning {
            fatal("topbar уже запущен", "Сокет \(Paths.socketPath) слушает другой экземпляр.")
            return
        } catch {
            fatal("Не удалось запуститься", "Сокет \(Paths.socketPath): \(error)")
            return
        }

        model.startPlayerIfEnabled()
        model.startKeepingAwakeIfEnabled()
        model.startClipboardIfEnabled()
        // Пробный показ: настоящий Dock не трогается, ряд берётся из переданного файла настроек Dock.
        if let i = CommandLine.arguments.firstIndex(of: "--debug-dock-preview"), i + 1 < CommandLine.arguments.count {
            dock = SystemDockController(island: model, preview: NSDictionary(contentsOfFile: CommandLine.arguments[i + 1]) as? [String: Any] ?? [:])
        } else {
            SystemDock.cleanUpAfterOwnDock()
            dock = SystemDockController(island: model)
        }
        dock.start()
        model.dock = dock
        menu.dock = dock
        if let i = CommandLine.arguments.firstIndex(of: "--debug-open-window"), i + 1 < CommandLine.arguments.count {
            let section = AppSection(rawValue: CommandLine.arguments[i + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.menu.showWindow(section) }
        }
        if !CommandLine.arguments.contains("--skip-onboarding") || CommandLine.arguments.contains("--debug-updater") { updater.start() }
        if CommandLine.arguments.contains("--debug-ping") { telemetry.pingIfNeeded() }
        if CommandLine.arguments.contains("--debug-feedback") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.telemetry.askFeedback() }
        }
        // Точное определение вкладки в Ghostty (cmux, Terminal и iTerm2 спросим, когда владелец окажется в них с сессией): узнать (и при необходимости спросить) разрешение «Автоматизация».
        if !CommandLine.arguments.contains("--skip-onboarding") { AutomationAccess.shared.refresh(TerminalScripting.ghostty, ask: true) }
        // У остальных терминалов только узнаём, дан ли доступ, не спрашивая: иначе после запуска первый переход к вкладке
        // Terminal лишь выводил его вперёд, пока владелец не побывает в нём с сессией.
        for id in TerminalScripting.drivers.keys where id != TerminalScripting.ghostty { AutomationAccess.shared.refresh(id, ask: false) }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.system.refreshScreens()
                self.model.noteScreenTransition()
                if !self.system.hasNotchScreen { self.model.releaseCards() }
                self.panel.layout()
            }
        })
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let id = app?.bundleIdentifier, TerminalScripting.supports(id) else { return }
                AutomationAccess.shared.refresh(id, ask: id == TerminalScripting.ghostty)
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.noteScreenTransition() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.releaseCards() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hub.tickNow(); self?.panel.layout() }
        })
        // Под замком и при погасшем экране остров не читает и не грузит; вернулся экран — догоняем, не дожидаясь событий.
        let screenReturned: @Sendable (Notification) -> Void = { [weak self] _ in
            // Система ещё секунду считает экран запертым.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self?.model.recomputeLayout() } }
        }
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: screenReturned))
        observers.append(DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: screenReturned))

        // Первый запуск: спросить согласие на сообщение автору, затем показать окно настройки (оно же объясняет, как пользоваться).
        // Дальше окно само открывается только пока не стоят хуки: без них остров ничего не видит.
        DispatchQueue.main.async { [weak self] in
            guard let self, !CommandLine.arguments.contains("--skip-onboarding") else { return }
            self.telemetry.askConsentIfNeeded()
            self.telemetry.pingIfNeeded()
            let hooksReady = HooksController().isInstalledAndHealthy()
            // Само окно открывается при первом запуске, а потом не чаще раза в сутки и только пока не стоят хуки.
            let dayAgo = Date().timeIntervalSince1970 - 24 * 3600
            if !Settings.setupGuideShown || (!hooksReady && Settings.setupGuideAutoOpenedAt < dayAgo) {
                Settings.setupGuideShown = true
                Settings.setupGuideAutoOpenedAt = Date().timeIntervalSince1970
                self.menu.showSetupGuide()
            }
        }
    }

    /// Запуск уже работающего topbar (из Finder, Spotlight, Dock) открывает окно программы.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        menu?.showWindow(nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { dock?.stop(); hub?.stop(); model?.player.stop(); model?.lidAwake.turnOff() }

    private func fatal(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
        NSApp.terminate(nil)
    }
}
