import AppKit
import TopbarCore

/// Профили системного Dock: правит ряд, меняет профиль, держит запущенными его виджеты и передаёт им состояние.
/// Пока владелец ничего не менял, настоящий ряд не трогается.
@MainActor
final class SystemDockController: ObservableObject {
    private static let bookKey = "systemDockProfiles"
    /// Таймер, включённый до профилей: работает как прежде, пока владелец не займётся рядом.
    private static let oldTilesKey = "systemDockTiles"
    /// Правки идут одна за другой, а Dock на каждую перезапускается: ждём, пока они утихнут.
    private static let editPause: Duration = .milliseconds(1200)

    @Published private(set) var book: SystemDockProfiles { didSet { updateShortcuts() } }
    /// Владелец уже менял ряд через topbar: есть что возвращать.
    @Published private(set) var isManaging: Bool
    /// Настоящий ряд прочитан. Без этого править нельзя: «как было» оказалось бы пустым Dock.
    @Published private(set) var canEdit = false
    let tiles: SystemDockTiles
    let calendar = DockCalendar()
    let weather: DockWeather
    let commands = DockCommands()
    var onShowWindow: (() -> Void)?
    /// Где открыть страницу Dock по просьбе значка. Страница забирает и сбрасывает.
    enum Focus: Equatable { case widgets, command(String) }
    @Published var focus: Focus?
    /// ⌃⌥ и цифра меняют профиль.
    @Published var areShortcutsOn = UserDefaults.standard.object(forKey: SystemDockController.shortcutsKey) as? Bool ?? true {
        didSet {
            if preview == nil { UserDefaults.standard.set(areShortcutsOn, forKey: Self.shortcutsKey) }
            updateShortcuts()
        }
    }
    private static let shortcutsKey = "dockProfileShortcuts"
    private let hotKeys = ProfileHotKeys()

    private let island: IslandViewModel
    private let writer = SystemDockWriter()
    private let row: SystemDockRow
    private let main = Bundle.main.bundleIdentifier ?? "dev.topbar.app"
    /// Пробный показ (`--debug-dock-preview`): ряд берётся из файла, настоящий Dock и настройки не трогаются.
    private let preview: [String: Any]?
    private var oldWidgets: [DockWidget] = []
    private var pending: Task<Void, Never>?
    private var isWriting = false
    private var sent: TileState?
    private var sending: Task<Void, Never>?
    private var cover: (image: NSImage, name: String)?
    private var actions: NSObjectProtocol?
    private var minuteTimer: Timer?

    init(island: IslandViewModel, preview: [String: Any]? = nil) {
        self.island = island
        self.preview = preview
        weather = DockWeather(isPreview: preview != nil)
        let root = URL(fileURLWithPath: Paths.supportDir + "/tiles")
        tiles = SystemDockTiles(main: main, root: root)
        row = SystemDockRow(main: main, tilesPath: root.path)
        let defaults = UserDefaults.standard
        func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            preview == nil ? defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) } : nil
        }
        if let stored = load(SystemDockProfiles.self, Self.bookKey) {
            book = stored
            isManaging = true
        } else {
            isManaging = false
            let old = load(SystemDockTileSettings.self, Self.oldTilesKey) ?? SystemDockTileSettings()
            oldWidgets = old.isTimerOn ? [.timer] : []
            book = SystemDockProfiles(entries: [], size: nil)
        }
        readRow()
    }

    func start() {
        guard preview == nil else { return }
        actions = DistributedNotificationCenter.default().addObserver(forName: .init(TileAction.name(main: main)), object: nil, queue: .main) { [weak self] note in
            let action = (note.object as? String).flatMap(TileAction.init(encoded:))
            MainActor.assumeIsolated { if let action { self?.perform(action) } }
        }
        island.onTileChange = { [weak self] in self?.send() }
        calendar.onChange = { [weak self] in self?.send() }
        weather.onChange = { [weak self] in self?.send() }
        commands.onChange = { [weak self] in self?.send() }
        hotKeys.onPress = { [weak self] digit in
            guard let self, let id = book.id(forShortcut: digit) else { return }
            select(id)
        }
        updateShortcuts()
        feed()
        send()
        Task { await tiles.run(widgets, groups: book.groups, commands: book.commands) }
        // Лимиты меняются и без событий сессий, а ряд владелец правит прямо в Dock.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.readRow(); self?.feed(); self?.send() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        minuteTimer = timer
    }

    func stop() { if preview == nil { tiles.stop() } }

    private func updateShortcuts() {
        hotKeys.set(count: preview == nil && areShortcutsOn && book.profiles.count > 1 ? book.profiles.count : 0)
    }

    /// Календарь, погода и свои команды — только пока их виджет в ряду.
    private func feed() {
        guard preview == nil else { return }
        if widgets.contains(.events) { calendar.refresh() }
        if widgets.contains(.weather) { weather.refresh() }
        commands.refresh(commandsInRow)
    }

    private var commandsInRow: [DockCommand] { widgets.compactMap { if case .command(let command) = $0 { command } else { nil } } }

    private var widgets: [DockWidget] {
        let inRow = book.active.widgets
        return isManaging ? inRow : inRow + oldWidgets.filter { old in !inRow.contains { $0.tileId == old.tileId } }
    }

    // MARK: ряд

    /// Владелец мог поправить ряд прямо в Dock: забираем это в текущий профиль. Пока своя правка не записана, она важнее.
    func readRow() {
        guard pending == nil, !isWriting else { return }
        let prefs = preview ?? SystemDockWriter.preferences()
        // Ряда в настройках нет вовсе — Dock ещё не записал его: пустым профиль от этого не становится.
        guard prefs[SystemDockRow.appsKey] != nil else { return }
        canEdit = true
        let entries = row.read(prefs, known: book.groups, commands: book.commands)
        let size = (prefs[SystemDockRow.sizeKey] as? NSNumber)?.doubleValue
        guard isManaging else {
            book = SystemDockProfiles(entries: entries, size: size)
            return
        }
        guard entries != book.active.entries || size != book.active.size else { return }
        let before = widgets
        book.active.entries = entries
        book.active.size = size
        save()
        if widgets != before { Task { await tiles.run(widgets, groups: book.groups, commands: book.commands) } }
    }

    /// Любая правка из окна программы. Ряд записывается, когда правки утихнут.
    func edit(_ change: (inout SystemDockProfiles) -> Void) {
        readRow()
        guard canEdit else { return }
        startManaging()
        change(&book)
        save()
        apply(after: Self.editPause)
    }

    func select(_ id: String) {
        guard id != book.activeId else { return }
        // Незаписанная правка относится к уходящему профилю и уже лежит в нём: читать ряд из Dock нельзя, там старое.
        readRow()
        guard canEdit else { return }
        startManaging()
        book.select(id)
        save()
        apply(after: .zero)
    }

    func addProfile() {
        let shown = preview == nil ? SystemDockWriter.shownSize() : nil
        edit { book in
            // Профилей стало несколько: значок, который их меняет, нужен в каждом.
            book.insert(.widget(.profile))
            book.add(id: UUID().uuidString, name: "Новый профиль", size: min(shown ?? 64, book.active.size ?? 64))
        }
    }

    func removeProfile(_ id: String) { edit { $0.remove(id) } }

    // MARK: свои виджеты

    var islandCommands: [DockCommand] { book.commands.filter(\.showsOnIsland) }

    /// Пока открыта вкладка «Виджеты»: запустить то, чему подошёл срок, стоит оно в Dock или нет.
    func refreshIslandCommands() { commands.refresh(islandCommands, slack: 0) }

    /// Отметка на ряд не влияет: Dock не перезапускаем.
    func setShowsOnIsland(_ id: String, _ isShown: Bool) {
        readRow()
        guard canEdit, var command = book.commands.first(where: { $0.id == id }) else { return }
        startManaging()
        command.showsOnIsland = isShown
        book.update(command)
        save()
        send()
    }

    /// Новый свой виджет сразу встаёт в ряд; возвращается его номер.
    func addCommand() -> String {
        let id = UUID().uuidString
        edit { _ = $0.addCommand(id: id, name: "Свой виджет") }
        return id
    }

    /// Сохранить правку. `shouldRun` — команда или название поменялись по кнопке: прежний ответ к ней не относится, запускаем сразу.
    func saveCommand(_ command: DockCommand, shouldRun: Bool) {
        edit { $0.update(command) }
        guard shouldRun, let saved = book.commands.first(where: { $0.id == command.id }) else { return }
        commands.forget(saved.id)
        commands.run(saved)
    }

    func deleteCommand(_ id: String) {
        edit { $0.deleteCommand(id) }
        commands.forget(id)
    }

    /// Название на ряд не влияет: Dock не перезапускаем.
    func renameProfile(_ id: String, to name: String) {
        // Поле ввода присылает своё значение и без правки, просто получив фокус.
        guard book.profiles.first(where: { $0.id == id })?.name != name else { return }
        readRow()
        guard canEdit else { return }
        startManaging()
        book.rename(id, to: name)
        save()
        send()
    }

    /// Порядок профилей на ряд не влияет: Dock не перезапускаем. Значок «Профиль» показывает их в новом порядке.
    func moveProfile(_ id: String, onto target: String) {
        guard id != target else { return }
        readRow()
        guard canEdit else { return }
        startManaging()
        book.moveProfile(id, onto: target)
        save()
        send()
    }

    private func startManaging() {
        guard !isManaging else { return }
        isManaging = true
        for widget in oldWidgets { book.insert(.widget(widget)) }
        oldWidgets = []
    }

    /// Ряд, каким он был до первой правки. Профили при этом забываются.
    func restoreOriginal() {
        pending?.cancel()
        pending = nil
        book = SystemDockProfiles(entries: book.original.entries, size: book.original.size)
        isManaging = false
        if preview == nil { UserDefaults.standard.removeObject(forKey: Self.bookKey) }
        apply(after: .zero)
    }

    private func apply(after delay: Duration) {
        pending?.cancel()
        pending = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            while isWriting || SystemDockWriter.isScreenLocked { try? await Task.sleep(for: .milliseconds(isWriting ? 50 : 1000)) }
            guard !Task.isCancelled else { return }
            pending = nil
            await write()
        }
    }

    private func write() async {
        guard preview == nil else { return }
        isWriting = true
        defer { isWriting = false }
        send()
        let profile = book.active, groups = book.groups, commands = book.commands, widgets = widgets
        await tiles.prepare(widgets)
        let prefs = SystemDockWriter.preferences()
        let size = (prefs[SystemDockRow.sizeKey] as? NSNumber)?.doubleValue
        // Сменился только состав группы — ряд тот же, перезапускать Dock незачем.
        if !row.isShown(profile.entries, in: prefs) || size != profile.size {
            let tiles = row.write(profile.entries)
            await writer.write([
                SystemDockRow.appsKey: tiles[SystemDockRow.appsKey], SystemDockRow.foldersKey: tiles[SystemDockRow.foldersKey],
                SystemDockRow.recentsKey: row.recents(prefs, with: profile.entries), SystemDockRow.sizeKey: profile.size,
            ])
        }
        await self.tiles.run(widgets, groups: groups, commands: commands)
        feed()
        DistributedNotificationCenter.default().postNotificationName(.init(SystemDockTile.redraw(main: main)), object: nil, userInfo: nil, deliverImmediately: true)
    }

    private func save() {
        guard preview == nil, let data = try? JSONEncoder().encode(book) else { return }
        UserDefaults.standard.set(data, forKey: Self.bookKey)
    }

    // MARK: значки

    /// Событий у острова много, значкам хватает последнего.
    private func send() {
        guard preview == nil, sending == nil else { return }
        sending = Task {
            try? await Task.sleep(for: .milliseconds(80))
            sending = nil
            let state = currentState()
            guard state != sent, let data = try? JSONEncoder().encode(state) else { return }
            try? FileManager.default.createDirectory(at: tiles.root, withIntermediateDirectories: true)
            do { try data.write(to: tiles.root.appendingPathComponent(TileState.fileName), options: .atomic) } catch { return }
            sent = state
            DistributedNotificationCenter.default().postNotificationName(.init(TileState.changed(main: main)), object: nil, userInfo: nil, deliverImmediately: true)
        }
    }

    private func currentState() -> TileState {
        var state = TileState()
        state.profiles = book.profiles.map { TileState.Profile(id: $0.id, name: $0.name, color: $0.color) }
        state.activeProfileId = book.activeId
        state.sessions = island.presenter.sessions.map {
            TileState.Session(id: $0.sessionId, title: island.label(for: $0).title, state: $0.status, note: $0.statusWord)
        }
        state.limits = ClaudeUsage.load(from: Paths.usagePath)?.current(now: Date().timeIntervalSince1970)
        if widgets.contains(.events) { state.agenda = TileState.Agenda(access: calendar.access, events: calendar.events) }
        let results = commandsInRow.compactMap { command in commands.results[command.id].map { (command.id, $0) } }
        if !results.isEmpty { state.commands = Dictionary(results) { first, _ in first } }
        if widgets.contains(.weather), let city = weather.city {
            state.weather = TileState.Weather(city: city.name, report: weather.report, isFailing: weather.isFailing)
        }
        if let playing = island.nowPlaying {
            state.music = TileState.Music(title: playing.title, artist: playing.artist, isPlaying: playing.playing, artwork: coverFile())
        }
        return state
    }

    /// Обложка лежит файлом рядом с состоянием; у каждой своё имя, прежняя удаляется.
    private func coverFile() -> String? {
        guard let image = island.artwork else { return nil }
        if let cover, cover.image === image { return cover.name }
        let side = 256
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // Обложка бывает не квадратной: середина заполняет квадрат.
        let scale = CGFloat(side) / CGFloat(min(source.width, source.height))
        let size = CGSize(width: CGFloat(source.width) * scale, height: CGFloat(source.height) * scale)
        context.draw(source, in: CGRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height))
        guard let data = context.makeImage().flatMap({ NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) })
        else { return nil }
        let name = "cover-\(UUID().uuidString).jpg"
        let files = FileManager.default
        try? files.createDirectory(at: tiles.root, withIntermediateDirectories: true)
        guard (try? data.write(to: tiles.root.appendingPathComponent(name))) != nil else { return nil }
        // Прежняя обложка ещё может читаться значком; остальные никому не нужны.
        let previous = cover?.name
        for file in (try? files.contentsOfDirectory(atPath: tiles.root.path)) ?? [] where file.hasPrefix("cover-") && file != name && file != previous {
            try? files.removeItem(at: tiles.root.appendingPathComponent(file))
        }
        cover = (image, name)
        return name
    }

    private func perform(_ action: TileAction) {
        switch action {
        case .selectProfile(let id): select(id)
        case .openSession(let id): if let session = island.presenter.sessions.first(where: { $0.sessionId == id }) { island.jump(to: session) }
        case .musicToggle: island.mediaToggle()
        case .musicNext: island.mediaNext()
        case .musicPrevious: island.mediaPrevious()
        case .configure: onShowWindow?()
        case .chooseCity: focus = .widgets; onShowWindow?()
        case .editCommand(let id): focus = .command(id); onShowWindow?()
        case .askCalendar: calendar.requestAccess()
        // Запускается только то, что стоит в ряду: номер из объявления сам по себе ничего не решает.
        case .runCommand(let id): if let command = commandsInRow.first(where: { $0.id == id }) { commands.run(command) }
        }
    }
}
