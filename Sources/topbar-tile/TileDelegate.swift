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
        }
        model.restore()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel == nil { show() } else { close(returningFocus: true) }
        return false
    }

    private func show() {
        let host = NSHostingView(rootView: TileChoices(model: model) { [weak self] returningFocus in self?.close(returningFocus: returningFocus) })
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
        }
        return menu
    }

    @objc private func startTimer(_ sender: NSMenuItem) { if let minutes = sender.representedObject as? Int { model.start(minutes: minutes) } }
    @objc private func startStopwatch() { model.startStopwatch() }
    @objc private func togglePause() { model.togglePause() }
    @objc private func reset() { model.reset() }
    @objc private func openApp(_ sender: NSMenuItem) {
        if let app = model.config.apps.first(where: { $0.bundleId == sender.representedObject as? String }) { model.open(app) }
    }
}
