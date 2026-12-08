import AppKit
import SwiftUI
import TopbarCore

/// Свой Dock: панель у нижнего края, показ по мыши и замена системного.
@MainActor
final class DockController {
    private static let enabledKey = "dockEnabled"
    private static let backupKey = "dockSystemBackup"

    let model: DockModel
    /// Живые значки в системном Dock: от того, включён ли свой Dock, не зависят.
    let tiles = SystemDockTiles()
    private let metrics = DockMetrics()
    private let panel: NSPanel
    private let host: NSHostingView<DockView>
    private var reveal = DockReveal()
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var revealTimer: Timer?
    private var badgeTimer: Timer?
    private var watchdog: Process?
    private var isMenuOpen = false
    private var screen: NSScreen?
    /// Пробный показ (`--debug-dock-preview`): системный Dock не трогаем и ничего не сохраняем.
    private let isPreview: Bool
    private var previewPrefs: [String: Any] = [:]
    private(set) var isRunning = false
    /// Переключили системный ↔ свой (из меню Dock, панели значков, настроек или меню приложения).
    var onToggle: (() -> Void)?
    /// Открыть окно программы на разделе Dock.
    var onShowSettings: (() -> Void)?
    var onShowSection: ((AppSection) -> Void)?

    init(island: IslandViewModel, isPreview: Bool = false) {
        self.isPreview = isPreview
        model = DockModel(island: island, isPreview: isPreview)
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // Как у списка значков: спрятанное окно «на всех столах» система может оставить не на всех.
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        host = NSHostingView(rootView: DockView(model: model, metrics: metrics))
        host.sizingOptions = []
        panel.contentView = host
        model.onChange = { [weak self] in
            DispatchQueue.main.async {
                self?.relayout()
                self?.updateTiles()
            }
        }
        model.onShowSettings = { [weak self] in self?.showSettings() }
        model.onShowSection = { [weak self] in self?.onShowSection?($0) }
        // Из своего меню: панель уберётся вместе с меню, поэтому после того, как оно закроется.
        model.onUseSystemDock = { [weak self] in DispatchQueue.main.async { self?.setEnabled(false) } }
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// При запуске приложения: включён — спрятать системный и показать свой; выключен, а прежние значения лежат
    /// (прошлый запуск оборвался) — вернуть системный.
    func launch() {
        updateTiles()
        tiles.start()
        if isEnabled {
            start()
        } else if let backup = storedBackup, SystemDock.isHidden {
            SystemDock.restore(backup)
            storedBackup = nil
        }
    }

    private func updateTiles() {
        if !isPreview { tiles.update(groups: SystemDockTile.groups(in: model.book)) }
    }

    /// Только для проверки: `--debug-dock-preview <настройки Dock>`, с `--debug-dock-shown` — виден всегда и с музыкой и группой.
    func startPreview(_ prefs: [String: Any], arguments: [String]) {
        previewPrefs = prefs
        model.importFromSystemDock(prefs)
        if arguments.contains("--debug-dock-shown") {
            model.style.isAlwaysVisible = true
            let soon = Date().addingTimeInterval(37 * 60), tomorrow = Date().addingTimeInterval(86400)
            model.events.useSample([
                AgendaEvent(id: "1", title: "Созвон по проекту", start: soon, end: soon.addingTimeInterval(1800), color: "#34c759"),
                AgendaEvent(id: "2", title: "Врач", start: tomorrow, end: tomorrow.addingTimeInterval(3600), color: "#ff9500"),
            ])
            let hour = (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600
            let reply = """
            {"utc_offset_seconds":18000,"current":{"time":\(hour),"temperature_2m":-4,"apparent_temperature":-9,"relative_humidity_2m":71,"weather_code":71,"is_day":1},
             "hourly":{"time":[\(hour + 3600),\(hour + 7200),\(hour + 10800),\(hour + 14400)],"temperature_2m":[-4,-3,-3,-5],"weather_code":[71,3,2,0],"is_day":[1,0,0,0]},
             "daily":{"time":[\(hour),\(hour + 86400),\(hour + 172800),\(hour + 259200),\(hour + 345600)],"weather_code":[71,3,0,61,75],"temperature_2m_max":[-2,1,3,4,-1],"temperature_2m_min":[-8,-6,-5,-1,-9]}}
            """
            if let report = WeatherReport(data: Data(reply.utf8)) {
                model.weather.useSample(WeatherCity(name: "Астана", place: "Казахстан", latitude: 0, longitude: 0), report)
            }
            for widget in [DockItem.music, .date, .timer, .events, .weather] { model.setWidget(widget, true) }
            for case .app(let app) in model.items.suffix(8).prefix(3) { model.group(app, into: model.groups.first?.id) }
            model.addProfile()
        }
        start()
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            start()
        } else {
            shutdown()
        }
        onToggle?()
    }

    func showSettings() {
        model.openPopoverId = nil
        onShowSettings?()
    }

    /// Окно программы открывается и при системном Dock: профиль настраивают до включения, ряд берётся из системного.
    func prepareForSettings() {
        if !model.hasItems { model.importFromSystemDock(isPreview ? previewPrefs : SystemDock.preferences()) }
        model.refreshRunning()
    }

    /// Свой Dock уже включали: объяснять заново, что случится с системным, незачем.
    var hasBeenUsed: Bool { UserDefaults.standard.bool(forKey: "dockWasUsed") || isEnabled }

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        // Отмечаем здесь, а не только при включении: у кого Dock уже включён с прошлого запуска, тому объяснять тоже незачем.
        UserDefaults.standard.set(true, forKey: "dockWasUsed")
        if !model.hasItems { model.importFromSystemDock(SystemDock.preferences()) }
        if !isPreview {
            // Пока системный уже спрятан нами (прошлый запуск не успел вернуть), прежними остаются сохранённые значения.
            let backup = SystemDock.backup(stored: storedBackup)
            storedBackup = backup
            SystemDock.hide(backup)
            watchdog = SystemDock.startWatchdog(backup)
        }
        model.startWatching()
        install()
        relayout()
    }

    /// Убрать свой Dock и вернуть системный. Выбор владельца (включён или нет) не меняется: это и выход из приложения.
    func shutdown() {
        guard isRunning else { return }
        isRunning = false
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        revealTimer?.invalidate()
        badgeTimer?.invalidate()
        model.stopWatching()
        panel.orderOut(nil)
        reveal = DockReveal()
        if !isPreview {
            watchdog?.terminate()
            watchdog = nil
            if let backup = storedBackup { SystemDock.restore(backup); storedBackup = nil }
        }
    }

    private var storedBackup: SystemDockBackup? {
        get { UserDefaults.standard.data(forKey: Self.backupKey).flatMap { try? JSONDecoder().decode(SystemDockBackup.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.backupKey) }
    }

    private func install() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in MainActor.assumeIsolated { self?.update() } }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.update() }
            return event
        }) { monitors.append(local) }
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (DockController) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }))
        }
        observe(.default, NSMenu.didBeginTrackingNotification) { $0.isMenuOpen = true }
        observe(.default, NSMenu.didEndTrackingNotification) { $0.isMenuOpen = false; $0.update() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.screen = nil; $0.relayout() }
        // Видимую панель на новый стол переносит только показ заново.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification) { controller in
            guard controller.panel.isVisible else { return }
            controller.panel.orderOut(nil)
            controller.panel.orderFrontRegardless()
        }
        // Пока Dock на экране, перечитываем счётчики и проверяем, не пора ли прятаться (мышь могла уйти без событий).
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                self.model.refreshBadges()
                self.update()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        badgeTimer = timer
    }

    /// Мышь двинулась или подошёл срок: показать или убрать.
    func update() {
        guard isRunning else { return }
        if model.style.isAlwaysVisible {
            revealTimer?.invalidate()
            if !panel.isVisible { show() }
            return
        }
        let mouse = NSEvent.mouseLocation
        let under = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame.insetBy(dx: 0, dy: -1), false) }
        let atEdge = under.map { mouse.y <= $0.frame.minY + 2 } ?? false
        var area = panel.frame.insetBy(dx: DockView.sideRoom, dy: 0)
        area.size.height -= DockView.labelHeight
        let overDock = reveal.isShown && area.insetBy(dx: -4, dy: -4).contains(mouse)
        if atEdge, !reveal.isShown { screen = under }
        let isHeld = isMenuOpen || model.openPopoverId != nil
        if reveal.update(atEdge: atEdge, overDock: overDock, isHeld: isHeld, now: ProcessInfo.processInfo.systemUptime) {
            reveal.isShown ? show() : hide()
        } else if !reveal.isShown, panel.isVisible, !isHeld, !overDock {
            hide()      // остался на экране после режима «виден всегда» или окна настройки
        }
        revealTimer?.invalidate()
        if let deadline = reveal.deadline {
            let timer = Timer(timeInterval: max(0.01, deadline - ProcessInfo.processInfo.systemUptime + 0.005), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
            RunLoop.main.add(timer, forMode: .common)
            revealTimer = timer
        }
    }

    private var currentScreen: NSScreen? { screen.flatMap { NSScreen.screens.contains($0) ? $0 : nil } ?? NSScreen.screens.first }

    private func frame(on screen: NSScreen) -> NSRect {
        var row = DockSizing.measure(model.tiles, spacing: model.style.spacing, isMusicNarrow: model.style.isMusicNarrow)
        if model.book.profiles.count > 1 { row = (row.units + 1, row.fixed + model.style.spacing) }
        let size = DockSizing.iconSize(preferred: model.style.iconSize, units: row.units, fixed: row.fixed, available: screen.frame.width - 16)
        metrics.iconSize = size
        let width = (row.units * size + row.fixed).rounded(.up) + 2 * DockView.sideRoom
        let height = size + 14 + DockView.labelHeight + DockView.margin
        return NSRect(x: (screen.frame.midX - width / 2).rounded(), y: screen.frame.minY, width: width, height: height)
    }

    private func relayout() {
        guard isRunning, let screen = currentScreen else { return }
        let target = frame(on: screen)
        if panel.isVisible { panel.setFrame(target, display: true) }
        update()
    }

    private func show() {
        guard let screen = currentScreen else { return }
        let target = frame(on: screen)
        model.refreshRunning()
        model.refreshBadges()
        panel.setFrame(Look.reduceMotion ? target : target.offsetBy(dx: 0, dy: -target.height / 2), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    private func hide() {
        model.openPopoverId = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.reveal.isShown, !self.model.style.isAlwaysVisible else { return }
                self.panel.orderOut(nil)
            }
        })
    }
}
