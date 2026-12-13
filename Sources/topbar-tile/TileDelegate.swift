import AppKit
import SwiftUI
import TopbarCore

/// Программа значка: рисует его, открывает окошко по щелчку и даёт меню по правой кнопке.
@MainActor
final class TileDelegate: NSObject, NSApplicationDelegate {
    private let model: TileModel
    private lazy var face = TileView(model: model)
    private var panel: NSPanel?
    private var outside: Any?
    /// Кто был впереди до щелчка по значку: щелчок делает впереди нас, а окна у значка нет.
    private var previous: NSRunningApplication?

    init(configPath: String) {
        model = TileModel(configPath: configPath)
    }

    static func mainMenu() -> NSMenu {
        let main = NSMenu(), item = NSMenuItem(), menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Завершить", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.submenu = menu
        main.addItem(item)
        return main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        previous = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.previous = app }
            }
        }
        NSApp.dockTile.contentView = face
        model.onChange = { [weak self] in
            self?.face.needsDisplay = true
            NSApp.dockTile.display()
            self?.fitPanel()
        }
        model.restore()
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init(TileState.changed(main: main)), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.readState() }
        }
        // Новый процесс Dock знает только значок пакета, а при смене вида значков рисунок нужен другой.
        for name in [SystemDockTile.redraw(main: main), "AppleInterfaceThemeChangedNotification", "AppleIconAppearanceThemeChangedNotification"] {
            center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    NSApp.dockTile.contentView = self?.face
                    self?.model.stir()
                    self?.model.onChange()
                }
            }
        }
    }

    /// Идентификатор topbar: ему значок передаёт просьбы.
    private let main = Bundle.main.object(forInfoDictionaryKey: SystemDockTile.mainKey) as? String ?? "dev.topbar.app"

    private func ask(_ action: TileAction) {
        DistributedNotificationCenter.default().postNotificationName(.init(TileAction.name(main: main)), object: action.encoded,
                                                                     userInfo: nil, deliverImmediately: true)
    }

    /// Ответ пришёл, пока окошко открыто: оно меняет высоту, а верх остаётся на месте.
    private func fitPanel() {
        guard let panel, let host = panel.contentView else { return }
        let size = host.fittingSize
        guard size != panel.frame.size else { return }
        panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel == nil { show() } else { close(returningFocus: true) }
        return false
    }

    private func show() {
        let host = NSHostingView(rootView: TileChoices(model: model, ask: { [weak self] in self?.ask($0) },
                                                       close: { [weak self] in self?.close(returningFocus: $0) }))
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        host.wantsLayer = true
        host.layer?.cornerRadius = 14
        host.layer?.masksToBounds = true
        panel.contentView = host
        // Рядом с курсором, то есть над значком, но целиком на экране.
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame.insetBy(dx: -2, dy: -2), false) }) ?? NSScreen.screens.first
        else { return }
        let area = screen.visibleFrame
        let x = min(max(mouse.x - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        let y = min(max(mouse.y + 40, area.minY + 8), area.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        self.panel = panel
        // Щелчок в любую другую программу закрывает окошко; щелчок по самому значку — через повторное открытие.
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let at = NSEvent.mouseLocation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                MainActor.assumeIsolated {
                    guard let self, let shown = self.panel, shown === panel, !shown.frame.contains(at) else { return }
                    self.close(returningFocus: false)
                }
            }
        }
    }

    /// `returningFocus` — вернуть вперёд того, кто был там до щелчка. Не нужно, когда человек сам уходит в другую программу.
    private func close(returningFocus: Bool) {
        if returningFocus, let previous {
            // Не сразу: повторный щелчок по значку ещё делает впереди нас и перебил бы возврат.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                MainActor.assumeIsolated {
                    guard NSApp.isActive else { return }
                    NSApp.yieldActivation(to: previous)
                    previous.activate()
                }
            }
        }
        panel?.orderOut(nil)
        panel = nil
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ value: Any? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            menu.addItem(item)
        }
        switch model.config.kind {
        case .timer:
            for minutes in [1, 5, 10, 25] { add("\(minutes) мин", #selector(startTimer(_:)), minutes) }
            add("Секундомер", #selector(startStopwatch))
            if model.timer.state != .idle {
                menu.addItem(.separator())
                if model.timer.state != .finished { add(model.timer.isPaused ? "Продолжить" : "Пауза", #selector(togglePause)) }
                add("Сбросить", #selector(reset))
            }
        case .group:
            for app in model.config.apps { add(app.name, #selector(openApp(_:)), app.bundleId) }
        case .profile:
            for profile in model.state.profiles {
                add(profile.name, #selector(request(_:)), TileAction.selectProfile(id: profile.id).encoded)
                menu.items.last?.state = profile.id == model.state.activeProfileId ? .on : .off
            }
            menu.addItem(.separator())
            add("Настроить…", #selector(request(_:)), TileAction.configure.encoded)
        case .claude:
            for session in model.state.sessions.prefix(12) {
                add("\(session.title) — \(session.note)", #selector(request(_:)), TileAction.openSession(id: session.id).encoded)
            }
        case .limits:
            for line in TileChoices.limitLines(model.state.limits, now: Date().timeIntervalSince1970) {
                menu.addItem(withTitle: "\(line.title): \(line.used), \(line.reset)", action: nil, keyEquivalent: "")
            }
        case .events:
            // На полноэкранном столе окошка не открыть: неделя целиком — здесь.
            let now = Date()
            if let agenda = model.state.agenda, agenda.access == .granted {
                let left = DockAgenda.upcoming(agenda.events, now: now)
                if left.isEmpty { menu.addItem(withTitle: "На этой неделе событий нет", action: nil, keyEquivalent: "") }
                for event in left.prefix(10) {
                    add("\(event.title) — \(DockAgenda.when(event, now: now, calendar: .current, locale: TileChoices.locale))", #selector(openCalendar))
                }
            } else {
                add("Дать доступ к календарю", #selector(request(_:)), TileAction.askCalendar.encoded)
            }
            menu.addItem(.separator())
            add("Открыть Календарь", #selector(openCalendar))
        case .weather:
            if let weather = model.state.weather, let report = weather.report {
                let condition = WeatherCondition(code: report.code, isDay: report.isDay)
                menu.addItem(withTitle: "\(weather.city): \(WeatherReport.degrees(report.temperature)), \(condition.text.lowercased())", action: nil, keyEquivalent: "")
                let hours = report.hours(after: Date().timeIntervalSince1970, count: 4)
                    .map { "\(TileChoices.clock($0.time, offset: report.utcOffset)): \(WeatherReport.degrees($0.temperature))" }
                if !hours.isEmpty { menu.addItem(withTitle: hours.joined(separator: "   "), action: nil, keyEquivalent: "") }
                menu.addItem(.separator())
                for day in report.days {
                    let text = WeatherCondition(code: day.code, isDay: true).text.lowercased()
                    menu.addItem(withTitle: "\(TileChoices.weekday(day.time, offset: report.utcOffset)): \(WeatherReport.degrees(day.low))…\(WeatherReport.degrees(day.high)), \(text)",
                                 action: nil, keyEquivalent: "")
                }
                menu.addItem(.separator())
            }
            add(model.state.weather == nil ? "Выбрать город…" : "Другой город…", #selector(request(_:)), TileAction.chooseCity.encoded)
        case .command:
            // На полноэкранном столе окошка не открыть: ответ целиком — здесь.
            let result = model.command
            for line in (result?.lines ?? []).prefix(10) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                menu.addItem(withTitle: line, action: nil, keyEquivalent: "")
            }
            if let failure = result?.failure { menu.addItem(withTitle: "Ошибка: \(failure)", action: nil, keyEquivalent: "") }
            if menu.items.isEmpty { menu.addItem(withTitle: result?.isRunning == true ? "Команда выполняется…" : "Ответа ещё не было", action: nil, keyEquivalent: "") }
            menu.addItem(.separator())
            add("Обновить", #selector(request(_:)), TileAction.runCommand(id: model.config.commandId ?? "").encoded)
            add("Изменить…", #selector(request(_:)), TileAction.editCommand(id: model.config.commandId ?? "").encoded)
        case .music:
            guard let music = model.state.music else { break }
            menu.addItem(withTitle: music.title, action: nil, keyEquivalent: "")
            add(music.isPlaying ? "Пауза" : "Играть", #selector(request(_:)), TileAction.musicToggle.encoded)
            add("Следующий", #selector(request(_:)), TileAction.musicNext.encoded)
            add("Предыдущий", #selector(request(_:)), TileAction.musicPrevious.encoded)
        }
        return menu
    }

    @objc private func request(_ sender: NSMenuItem) {
        if let action = (sender.representedObject as? String).flatMap(TileAction.init(encoded:)) { ask(action) }
    }
    @objc private func openCalendar() { TileModel.openCalendar() }
    @objc private func startTimer(_ sender: NSMenuItem) { if let minutes = sender.representedObject as? Int { model.start(minutes: minutes) } }
    @objc private func startStopwatch() { model.startStopwatch() }
    @objc private func togglePause() { model.togglePause() }
    @objc private func reset() { model.reset() }
    @objc private func openApp(_ sender: NSMenuItem) {
        if let app = model.config.apps.first(where: { $0.bundleId == sender.representedObject as? String }) { model.open(app) }
    }
}
