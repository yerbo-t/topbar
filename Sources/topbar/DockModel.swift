import AppKit
import ApplicationServices
import Combine
import TopbarCore

/// Что показывает свой Dock и что с этим можно сделать.
@MainActor
final class DockModel: ObservableObject {
    private static let profilesKey = "dockProfiles"
    /// До профилей ряд и вид хранились отдельно: из них делается первый профиль.
    private static let itemsKey = "dockItems"
    private static let styleKey = "dockStyle"

    @Published var book = DockProfiles() {
        didSet {
            save(book, Self.profilesKey)
            openPopoverId = nil
            rebuild()
            onChange?()
        }
    }
    var items: [DockItem] { get { book.active.items } set { book.active.items = newValue } }
    var style: DockStyle { get { book.active.style } set { book.active.style = newValue } }
    @Published private(set) var tiles: [DockTile] = []
    /// Счётчики на значках по пути приложения.
    @Published private(set) var badges: [String: String] = [:]
    /// Раскрытое окошко (группа или таймер): пока открыто, Dock не прячется.
    @Published var openPopoverId: String?
    @Published private(set) var isTrashFull = false
    /// Один на все профили: смена профиля отсчёт не прерывает.
    @Published private(set) var timer = DockTimer()
    private var ticker: Timer?
    let events = DockEvents()
    let weather = DockWeather()
    var onShowSection: ((AppSection) -> Void)?

    /// Ряд или вид изменились: панели пора пересчитать размер.
    var onChange: (() -> Void)?
    var onShowSettings: (() -> Void)?
    /// Группа, открытая на странице «Группы» окна программы.
    @Published var editedGroupId: String?
    var onUseSystemDock: (() -> Void)?
    /// Плеер тот же, что на острове.
    let island: IslandViewModel
    /// Пробный показ ничего не сохраняет.
    private let isPreview: Bool
    private var observers: [NSObjectProtocol] = []
    private var running: [DockApp] = []

    init(island: IslandViewModel, isPreview: Bool = false) {
        self.island = island
        self.isPreview = isPreview
        book = load(DockProfiles.self, Self.profilesKey)
            ?? DockProfiles(items: load([DockItem].self, Self.itemsKey) ?? [], style: load(DockStyle.self, Self.styleKey) ?? DockStyle())
    }

    var hasItems: Bool { !items.isEmpty }

    func importFromSystemDock(_ prefs: [String: Any]) { items = DockImport.items(from: prefs) }

    func startWatching() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunning() }
            })
        }
        refreshRunning()
    }

    func stopWatching() {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    func refreshRunning() {
        running = NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated, let id = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            return DockApp(bundleId: id, path: url.path, name: app.localizedName ?? id)
        }
        rebuild()
    }

    private func rebuild() {
        let next = DockLayout.tiles(items: items, running: running)
        guard next != tiles else { return }
        tiles = next
        onChange?()
    }

    /// Счётчики и корзина: перечитываются, пока Dock на экране.
    func refreshBadges() {
        if items.contains(.events) { events.refresh() }
        if items.contains(.weather) { weather.refresh() }
        isTrashFull = SystemDock.preferences()["trash-full"] as? Bool ?? false
        guard AXIsProcessTrusted(), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            badges = [:]
            return
        }
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var found: [String: String] = [:]
        for list in attribute(app, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for item in attribute(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                guard let label = attribute(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let url = attribute(item, kAXURLAttribute) as? URL else { continue }
                found[url.path] = label
            }
        }
        if found != badges { badges = found }
    }

    // MARK: таймер

    private var now: Double { Date().timeIntervalSince1970 }

    func startTimer(minutes: Int) {
        timer.start(seconds: Double(minutes * 60), now: now)
        watchTimer()
    }

    func startStopwatch() {
        timer.startStopwatch(now: now)
        watchTimer()
    }

    func toggleTimerPause() {
        if timer.isPaused { timer.resume(now: now) } else { timer.pause(now: now) }
        watchTimer()
    }

    func resetTimer() {
        timer.reset()
        watchTimer()
    }

    /// Пока идёт отсчёт, раз в секунду проверяем, не вышло ли время: Dock в это время может быть спрятан.
    private func watchTimer() {
        ticker?.invalidate()
        ticker = nil
        guard case .running = timer.state else { return }
        let next = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.timer.tick(now: self.now) else { return }
                NSSound(named: "Glass")?.play()
                self.watchTimer()
            }
        }
        RunLoop.main.add(next, forMode: .common)
        ticker = next
    }

    // MARK: профили

    func selectProfile(_ id: String) { book.select(id) }
    func addProfile() { book.add(id: UUID().uuidString, name: "Новый профиль") }
    func removeProfile(_ id: String) { book.remove(id) }
    func renameProfile(_ id: String, to name: String) { book.rename(id, to: name) }

    // MARK: действия

    func icon(path: String) -> NSImage { NSWorkspace.shared.icon(forFile: path) }

    /// Открывает через службы запуска: так разворачивается и свёрнутое окно.
    func open(_ app: DockApp) {
        openPopoverId = nil
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    func open(path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }

    func openTrash() {
        if let url = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(url) }
    }

    func reveal(path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }

    func runningApp(_ bundleId: String) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first }

    func hide(_ app: DockApp) { runningApp(app.bundleId)?.hide() }
    func quit(_ app: DockApp) { runningApp(app.bundleId)?.terminate() }

    func isPinned(_ app: DockApp) -> Bool { items.contains { $0.id == "app:\(app.bundleId)" } }
    func pin(_ app: DockApp) { items = DockLayout.pinning(app, in: items) }
    func remove(_ id: String) {
        if id == DockItem.timer.id { resetTimer() }
        items = DockLayout.removing(id, from: items)
    }
    /// Стоит в ряду сам или внутри группы.
    func isInRow(_ app: DockApp) -> Bool { DockLayout.taking(app.bundleId, from: items) != items }
    func unpin(_ app: DockApp) { items = DockLayout.taking(app.bundleId, from: items) }
    func addGroup() -> String {
        let id = UUID().uuidString
        items = DockLayout.adding(.group(DockGroup(id: id, name: "Группа", apps: [])), to: items)
        return id
    }
    /// «+» в окошке группы: приложения добавляют на странице групп, там поиск и отметки.
    func editGroup(_ groupId: String) {
        editedGroupId = groupId
        showSettings(.dockGroups)
    }

    func showSettings(_ section: AppSection) {
        openPopoverId = nil
        onShowSection?(section)
    }
    func renameGroup(_ groupId: String, to name: String) { items = DockLayout.renaming(groupId, to: name, in: items) }
    func move(_ id: String, onto target: String) { items = DockLayout.moving(id, onto: target, in: items) }
    func group(_ app: DockApp, into groupId: String?) { items = DockLayout.grouping(app, into: groupId, newId: UUID().uuidString, in: items) }
    func removeFromGroup(_ app: DockApp) { items = DockLayout.pinning(app, in: DockLayout.taking(app.bundleId, from: items)) }
    func ungroup(_ id: String) { openPopoverId = nil; items = DockLayout.ungrouping(id, in: items) }
    func addSpacer() { items = DockLayout.adding(.spacer(id: UUID().uuidString), to: items) }
    /// Каждый виджет стоит в ряду по одному.
    func setWidget(_ widget: DockItem, _ isOn: Bool) {
        if !isOn { remove(widget.id) } else if !items.contains(widget) { items = DockLayout.adding(widget, to: items) }
        if isOn, widget == .events { events.requestAccess() }
    }
    func addFolder(path: String) { if !items.contains(.folder(path: path)) { items.append(.folder(path: path)) } }
    func addApp(at url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        pin(DockApp(bundleId: id, path: url.path, name: FileManager.default.displayName(atPath: url.path)))
    }

    var groups: [DockGroup] { items.compactMap { if case .group(let group) = $0 { group } else { nil } } }

    func open(files: [URL], with app: DockApp) {
        NSWorkspace.shared.open(files, withApplicationAt: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    func trash(_ files: [URL]) { NSWorkspace.shared.recycle(files) { _, _ in } }

    // MARK: хранение

    private func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard !isPreview, let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        guard !isPreview, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
