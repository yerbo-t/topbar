import AppKit
import Combine
import os
import SwiftUI
import TopbarCore

/// Связывает хаб сессий с видом: хранит состояние острова и принимает действия владельца.
@MainActor
final class IslandViewModel: ObservableObject {
    private(set) var presenter = IslandPresenter() { didSet { onTileChange?() } }
    /// Изменилось то, что показывают значки в Dock: сессии, их имена, музыка.
    var onTileChange: (() -> Void)?
    /// Подписи сессий: крупно имя сессии (или проект), мелко проект и ветка.
    @Published private(set) var labels: [String: SessionLabel] = [:] { didSet { onTileChange?() } }
    /// Что играет в системе (nil — ничего) и обложка; положение в треке считает вид сам.
    @Published private(set) var nowPlaying: NowPlaying? { didSet { onTileChange?() } }
    private var sourceCache: (pid: Int, app: NSRunningApplication?)?
    @Published private(set) var artwork: NSImage? { didSet { onTileChange?() } }
    private var pausedSince: Date?
    private var pauseTimer: DispatchWorkItem?
    let player = NowPlayingService()
    let lidAwake = LidAwake()
    /// Фигура острова: меняется пружиной, пока окно больше неё (см. `IslandPanelController.layout`).
    @Published var figure = IslandFigure(rest: .init(x: 0, width: 0), neck: .init(x: 0, width: 0), body: .init(x: 0, width: 0),
                                        shoulder: 0, drop: 0, radius: 11)
    /// Размеры считаются один раз на изменение (замер текста не должен повторяться при каждой перерисовке).
    private(set) var size: CGSize = .zero
    /// Раскладка «ушей» свёрнутого острова: подстраивается под свободное место до меню приложения слева и до значков справа.
    private(set) var ears = EarLayout(style: .full, left: [], right: [], leftWidth: 110, rightWidth: 110)
    /// Свободное место по сторонам выреза: слева — до последнего меню приложения, справа — до первого значка
    /// (nil — места вдоволь или не удалось узнать).
    private var space = Space(left: nil, right: nil)
    private var availableRight: CGFloat? { space.right }
    private var spaceCheckedAt = Date.distantPast
    /// Переход между столами и экранами: пока идёт, значки в строке меню перекладываются и замеру места верить нельзя.
    private var spaceFrozenUntil = Date.distantPast
    /// Новое значение свободного места принимается, когда два замера подряд его подтвердили (мигание на переходах отсекается).
    private var pendingFree: (value: Space, seen: Int)?
    private var hasMeasuredSpace = false
    private var pendingSessions: [Session]?
    private var flushTask: Task<Void, Never>?
    /// Список раскрыт кликом (остаётся, пока владелец не свернёт); наведением раскрывается временно.
    private var pinned = false
    private var hoverTask: Task<Void, Never>?

    /// Ответ на вопрос Claude, который набирается на карточке: какой вопрос по счёту и что уже выбрано.
    struct AskDraft: Equatable {
        var requestId: String?
        var index = 0
        var picks: [String: [String]] = [:]
        /// Ответ уже отправлен хабу: повторные нажатия, пока карточка не закрылась, игнорируются.
        var sending = false
        /// Что пошло не так при отправке ответа (показывается на карточке, пока владелец не нажмёт что-то ещё).
        var notice: String?
    }
    /// Журнал вопросов (без текстов вопросов и ответов): `log show --predicate 'subsystem == "dev.topbar.app"'`.
    private static let askLog = Logger(subsystem: "dev.topbar.app", category: "ask")
    private(set) var ask = AskDraft()

    /// Значки строки меню: из них собираются плитки закреплённых в панели острова (nil — не подключено).
    /// Лимиты Claude для верхнего ряда раскрытого острова (nil — не подключены или окна уже обнулились).
    private(set) var usage: ClaudeUsage?
    private var usageTask: Task<Void, Never>?
    var icons: MenuBarListModel?
    /// Показания вкладки «Mac».
    let mac = MacStatsModel()
    /// История для вкладки «Буфер».
    let clipboard = ClipboardModel()
    /// Текст играющей песни; открыт ли он, помнится до выхода из приложения.
    let lyrics = LyricsModel()
    private(set) var isLyricsOpen = false
    let cleaner = CleanerModel()
    let like = LikeModel()
    /// Свои виджеты для вкладки «Виджеты».
    weak var dock: SystemDockController?
    private var widgetsTask: Task<Void, Never>?

    let hub: SessionHub
    let system: SystemState
    var geometry: NotchGeometry?
    /// Вызывается после каждого изменения, которое может поменять размер окна.
    var onLayoutChange: (() -> Void)?
    /// Кнопка «Изменить» у закреплённых значков: открыть настройку значков строки меню.
    var onEditPins: (() -> Void)?

    init(hub: SessionHub, system: SystemState) {
        self.hub = hub
        self.system = system
        self.geometry = NotchGeometry.find()

        hub.onChange = { [weak self] sessions in
            MainActor.assumeIsolated { self?.enqueue(sessions) }
        }
        hub.onRequestOpened = { [weak self] request, _ in
            MainActor.assumeIsolated {
                self?.flushPending()   // карточке нужны свежие сессии
                self?.apply { $0.requestOpened(request.requestId) }
            }
        }
        hub.onRequestClosed = { [weak self] id in
            MainActor.assumeIsolated { self?.apply { $0.requestClosed(id) } }
        }
        hub.onSessionDone = { [weak self] session in
            MainActor.assumeIsolated { self?.sessionDone(session) }
        }
        // Решение «раскрывать ли остров сам» принимаем на главном потоке (AppleScript не любит других) и не блокируем хаб.
        hub.autoOpenDecider = { [weak self] session, _, done in
            Task { @MainActor in
                guard let self, !CommandLine.arguments.contains("--debug-no-autoopen") else { return done(false) }
                done(self.system.hasNotchScreen && !self.isWatching(session))
            }
        }
        player.onMessage = { [weak self] message in self?.handle(message) }
        player.onUnavailable = { [weak self] in self?.playerUnavailable() }
        recomputeLayout()
    }

    // MARK: плеер

    func startPlayerIfEnabled() {
        // Отладка: показать плеер без настоящей музыки (`--debug-fake-player`) — трек играет от «приложения» topbar.
        if CommandLine.arguments.contains("--debug-fake-player") {
            nowPlaying = NowPlaying(title: "Ночной маршрут", artist: "Demo Tape", album: nil, playing: true, duration: 214, elapsed: 83,
                                    rate: 1, timestamp: Date(), pid: Int(ProcessInfo.processInfo.processIdentifier))
            updateMediaActive()
            return
        }
        if Settings.playerEnabled { player.start() }
    }

    /// Включить или выключить режим «не спать с закрытой крышкой». Система не дала поставить запрет — режим остаётся выключенным.
    func setKeepingAwake(_ isOn: Bool) {
        if !isOn { lidAwake.turnOff() }
        let isApplied = isOn && lidAwake.turnOn()
        Settings.keepsAwakeWithLidClosed = isApplied
        apply { $0.setKeepingAwake(isApplied) }
    }

    func startKeepingAwakeIfEnabled() {
        if Settings.keepsAwakeWithLidClosed { setKeepingAwake(true) }
    }

    func setPlayerEnabled(_ on: Bool) {
        Settings.playerEnabled = on
        if on {
            player.start()
        } else {
            player.stop()
            nowPlaying = nil
            artwork = nil
            updateMediaActive()
        }
    }

    private func playerUnavailable() {
        nowPlaying = nil
        artwork = nil
        updateMediaActive()
    }

    private func handle(_ message: NowPlayingMessage) {
        switch message {
        case .state(let state, let art):
            applyArtwork(art.ignoringTransientClear(previous: nowPlaying, current: state))
            let justPaused = (nowPlaying?.playing ?? false) && !state.playing
            nowPlaying = state
            if state.playing { pausedSince = nil } else if justPaused || pausedSince == nil { pausedSince = Date() }
        case .nothing(let art):
            applyArtwork(art)
            nowPlaying = nil
            pausedSince = nil
        case .failure:
            nowPlaying = nil
        }
        updateMediaActive()
        // Новый трек при раскрытом списке: сердечко ищется заново.
        updateSampling()
    }

    private func applyArtwork(_ update: ArtworkUpdate) {
        switch update {
        case .unchanged: break
        case .cleared: artwork = nil
        case .data(let data): artwork = NSImage(data: data)
        }
    }

    /// Показывать ли плеер: играет или недавно поставлен на паузу. Когда пауза затянется, остров уберёт плеер сам.
    private func updateMediaActive() {
        let visible = Settings.playerEnabled && MediaVisibility.isVisible(nowPlaying, pausedSince: pausedSince, now: Date())
        apply { $0.setMedia(active: visible) }
        pauseTimer?.cancel()
        if visible, let nowPlaying, !nowPlaying.playing, let pausedSince {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.updateMediaActive() } }
            pauseTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, MediaVisibility.pauseGrace - Date().timeIntervalSince(pausedSince) + 0.5), execute: work)
        }
    }

    /// Пауза или «играть» — явной командой по тому, что показано, а не «переключить»: так не перепутаем, если состояние устарело.
    func mediaToggle() {
        let willPlay = !(nowPlaying?.playing ?? false)
        player.send(willPlay ? .play : .pause)
        optimisticPlaying(willPlay)
    }
    func mediaNext() { player.send(.next) }
    func mediaPrevious() { player.send(.previous) }

    func mediaSeek(to seconds: Double) {
        player.send(.seek(seconds))
        if var state = nowPlaying {
            state.elapsed = seconds
            state.timestamp = Date()
            nowPlaying = state
        }
    }

    /// Кнопка реагирует сразу, не дожидаясь ответа системы (он придёт через ~0,1 с и поправит, если что).
    private func optimisticPlaying(_ playing: Bool) {
        guard var state = nowPlaying else { return }
        state.elapsed = state.position(at: Date())
        state.timestamp = Date()
        state.playing = playing
        nowPlaying = state
    }

    /// Приложение, откуда играет музыка (Dia, Spotify…): по pid; если pid у служебного процесса (браузер, помощник), то
    /// приложение с окном среди его предков. nil — не нашли.
    var mediaSourceApp: NSRunningApplication? {
        guard let pid = nowPlaying?.pid, pid > 0 else { return nil }
        // Вид спрашивает это на каждом обновлении (раз в секунду, пока идёт трек): обход процессов запоминаем по pid.
        if let cached = sourceCache, cached.pid == pid, cached.app?.isTerminated != true { return cached.app }
        var found: NSRunningApplication?
        if let app = NSRunningApplication(processIdentifier: pid_t(pid)), app.activationPolicy != .prohibited, app.bundleIdentifier != nil {
            found = app
        } else if let id = SessionJumper.windowedAppBundleId(ancestorOf: Int32(pid)) {
            found = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
        }
        sourceCache = (pid, found)
        return found
    }

    var mediaSourceName: String? { mediaSourceApp?.localizedName }

    /// Вывести вперёд приложение-источник музыки и свернуть остров.
    func openMediaSource() {
        guard let app = mediaSourceApp else { return }
        app.unhide()
        app.activate()
        collapse()
    }

    /// Владелец смотрит на сессию: приложение-хост активно, а для терминалов с точным определением (Ghostty, cmux, Terminal, iTerm2) —
    /// ещё и вкладка сессии в фокусе.
    func isWatching(_ session: Session) -> Bool {
        let front = system.frontmostBundleId
        var focused: String?
        if let front, WatchPolicy.hostBundleId(of: session) == front, TerminalScripting.supports(front) {
            // Первый раз, когда владелец в терминале с сессией, спросим «Автоматизацию»: тогда узнаем и вкладку.
            if !AutomationAccess.shared.isGranted(front) { AutomationAccess.shared.refresh(front, ask: true) }
            if TerminalTab.key(for: session, bundleId: front) != nil { focused = TerminalScripting.focusedKey(bundleId: front) }
        }
        return WatchPolicy.isWatching(session, frontmostBundleId: front, focusedKey: focused)
    }

    var mode: IslandMode { presenter.mode }

    /// Подпись сессии для вида; пока подписи не посчитаны — проект и ветка.
    func label(for session: Session) -> SessionLabel {
        labels[session.sessionId] ?? SessionLabel(title: session.name ?? session.project, project: session.name == nil ? nil : session.project, branch: session.branch)
    }


    // MARK: размеры

    /// Раскрытый список: сессии по проектам и размеры панели. Считаются вместе с размером окна.
    private(set) var groups: [ProjectGroup] = []
    private(set) var listLayout = IslandListLayout.make(groups: [], hasPlayer: false, notchHeight: 32, screenHeight: 900)

    /// Пересчитать размеры; зовётся после каждого изменения состояния и смены экрана.
    func recomputeLayout() {
        ears = computeEars()
        groups = ProjectGroup.make(presenter.sessions)
        listLayout = IslandListLayout.make(groups: groups, hasPlayer: presenter.mediaActive,
                                           usageMeters: [usage?.fiveHour, usage?.sevenDay].compactMap { $0 }.count,
                                           notchHeight: geometry?.notchHeight ?? 32,
                                           screenHeight: geometry?.screen.frame.height ?? 900)
        size = computeSize()
        // Здесь, а не только при смене режима: вырез может пропасть и вернуться под раскрытым списком.
        updateSampling()
    }

    private func computeEars() -> EarLayout {
        // Только плеер, без сессий: слева обложка, справа «эквалайзер».
        // Только режим «не спать», без сессий и музыки: слева его знак, справа пустая «крышка».
        if presenter.isKeepingAwake, !presenter.mediaActive, presenter.summaryChips.isEmpty {
            let width = EarLayout.minThumbEar
            // Меню приложения вплотную к вырезу: знак уходит направо.
            let leftWidth: CGFloat = (space.left ?? width) < width ? 0 : width
            return EarLayout(style: .compact, left: [], right: [], leftWidth: leftWidth, rightWidth: min(width, availableRight ?? width))
        }
        if presenter.mediaActive, presenter.summaryChips.isEmpty {
            let width: CGFloat = 42
            // Меню приложения вплотную к вырезу: обложка уходит направо, «эквалайзер» убирается.
            if let left = space.left, left < width {
                return EarLayout(style: .compact, left: [], right: [], leftWidth: 0, rightWidth: min(width, availableRight ?? width), showsMedia: true)
            }
            return EarLayout(style: .compact, left: [], right: [], leftWidth: width, rightWidth: min(width, availableRight ?? width))
        }
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        return EarLayout.make(chips: presenter.summaryChips, availableLeft: space.left, availableRight: availableRight, withMedia: presenter.mediaActive) {
            ceil(($0 as NSString).size(withAttributes: [.font: font]).width)
        }
    }

    /// Перешли на другой стол или поменялись параметры экрана: ближайшие две секунды значки справа не меряем.
    func noteScreenTransition() {
        spaceFrozenUntil = Date().addingTimeInterval(2)
        pendingFree = nil
    }

    /// Узнать, сколько места по сторонам выреза: слева — до последнего меню приложения, справа — до первого значка. true — место
    /// изменилось и остров надо пересобрать. Значки меняются сами по себе (SwiftBar меняет заголовок, приложения добавляют и
    /// убирают значки), поэтому пока остров свёрнут, это проверяется раз в пару секунд. Чтобы «уши» не дёргались при переходе
    /// между столами, новое значение принимается только после двух одинаковых замеров подряд, а значки справа во время перехода
    /// не меряются; самый первый замер — сразу. `onlyLeft` — сменилось приложение: у него другие только меню слева.
    @discardableResult
    func refreshMenuBarSpace(force: Bool = false, immediate: Bool = false, onlyLeft: Bool = false) -> Bool {
        guard let geometry else { return false }
        if !force, Date().timeIntervalSince(spaceCheckedAt) < 0.5 { return false }
        spaceCheckedAt = Date()
        // Во время перехода между столами окна значков то пропадают, то появляются — такому замеру справа верить нельзя.
        // Меню слева «Универсальный доступ» сообщает верно и в переходе, и когда строка меню спрятана (полноэкранное окно):
        // строка выезжает при наведении, и меню оказываются ровно на этих местах. Поэтому левую сторону меряем всегда, иначе
        // уши от прежнего приложения накрывали «Справку» браузера, пока таймер не догонял.
        let skipsRight = onlyLeft || Date() < spaceFrozenUntil
        var right: MenuBarLayout.FreeSpace = skipsRight ? .unknown : MenuBarLayout.freeSpaceRightOfNotch(on: geometry.screen, notchWidth: geometry.notchWidth)
        var left = MenuBarLayout.freeSpaceLeftOfNotch(on: geometry.screen, notchWidth: geometry.notchWidth)
        // Отладка: подставить свободное место (`--debug-free-right 36`, `--debug-free-left 0`), чтобы проверить виды ушей.
        if let value = Self.debugValue("--debug-free-right") { right = .points(value) }
        if let value = Self.debugValue("--debug-free-left") { left = .points(value) }
        // Сторона, которую не разглядеть (значки справа: строка спрятана или идёт переход; меню слева: нет «Универсального
        // доступа»), остаётся при последнем известном месте.
        func value(_ sample: MenuBarLayout.FreeSpace, _ last: CGFloat?) -> CGFloat? {
            switch sample {
            case .unknown: return last
            case .unlimited: return nil
            case .points(let v): return v
            }
        }
        let free = Space(left: value(left, space.left), right: value(right, space.right))
        // «Первый замер — сразу» относится к значкам справа: пока их не видели, справа места «вдоволь» лишь по догадке.
        let settled = hasMeasuredSpace
        if right != .unknown { hasMeasuredSpace = true }
        if free.same(as: space) {
            pendingFree = nil
            return false
        }
        if settled, !immediate {
            if let pending = pendingFree, pending.value.same(as: free) { pendingFree = (free, pending.seen + 1) } else { pendingFree = (free, 1) }
            guard (pendingFree?.seen ?? 0) >= 2 else { return false }
        }
        pendingFree = nil
        space = free
        recomputeLayout()
        return true
    }

    private static func debugValue(_ flag: String) -> CGFloat? {
        guard let i = CommandLine.arguments.firstIndex(of: flag), i + 1 < CommandLine.arguments.count,
              let value = Double(CommandLine.arguments[i + 1]) else { return nil }
        return CGFloat(value)
    }

    /// Команда карточки по строкам экрана: раскладывается один раз на запрос, а не при каждом пересчёте размеров.
    private var codeCache: (requestId: String, block: CodeBlock)?

    func codeBlock(for request: PermissionRequest) -> CodeBlock {
        if let codeCache, codeCache.requestId == request.requestId { return codeCache.block }
        let block = CodeBlock(request)
        codeCache = (request.requestId, block)
        return block
    }

    /// Сдвиг центра окна от середины экрана: свёрнутый остров может быть несимметричным (справа места мало).
    var centerShift: CGFloat {
        presenter.mode == .collapsed ? (ears.rightWidth - ears.leftWidth) / 2 : 0
    }

    /// Радиус нижних углов: у свёрнутого острова — как у выреза, у раскрытого — мягче.
    var cornerRadius: CGFloat { presenter.mode == .collapsed ? 11 : 28 }

    /// На сколько окно острова отступает от верха экрана: раскрытый список висит под вырезом и строку меню не накрывает.
    var topInset: CGFloat { presenter.mode == .list ? (geometry?.notchHeight ?? 32) : 0 }

    /// Левый край содержимого от края экрана. Считается от середины экрана, а не от фигуры: содержимое сразу стоит на своём
    /// месте, а фигура раскрывает и прячет его.
    var contentX: CGFloat {
        guard let screen = geometry?.screen.frame else { return 0 }
        return (screen.width / 2 + centerShift - size.width / 2).rounded()
    }

    private func computeSize() -> CGSize {
        let notchH = geometry?.notchHeight ?? 32
        let notchW = geometry?.notchWidth ?? 200
        switch presenter.mode {
        case .hidden:
            return .zero
        case .collapsed:
            return CGSize(width: notchW + ears.leftWidth + ears.rightWidth, height: notchH)
        case .list:
            return CGSize(width: listLayout.width, height: listLayout.height)
        case .card:
            guard let card = presenter.currentCard else { return .zero }
            let m = CardMetrics.self
            let label = label(for: card.session)
            let hasContext = !label.context.isEmpty || card.session.hostApp != nil
            let header = m.titleLine + (hasContext ? m.contextLine : 0)
            if let questions = card.request.questions {
                let index = min(ask.index, questions.count - 1)
                let body = QuestionMetrics.bodyHeight(questions[index], index: index, count: questions.count, notice: ask.notice != nil)
                return CGSize(width: m.width, height: ceil(notchH + m.top + header + m.afterHeader + body + m.beforeActions + m.actions + m.bottom))
            }
            let question = CGFloat(m.lines(card.request.question, font: m.questionFont, limit: 2)) * m.questionLine
            let purpose = card.request.purpose.map { m.purposeGap + CGFloat(m.lines($0, font: m.purposeFont, limit: 2)) * m.purposeLine } ?? 0
            let around = notchH + m.top + header + m.afterHeader + question + purpose + m.beforeCode + 2 * m.codePad + 2 + m.beforeActions + m.actions + m.bottom
            let screenHeight = geometry?.screen.frame.height ?? 900
            let limit = max(m.minCodeRows, Int((screenHeight * m.screenShare - around) / m.codeLine))
            let code = CGFloat(min(codeBlock(for: card.request).rows.count, limit)) * m.codeLine
            return CGSize(width: m.width, height: ceil(around + code))
        }
    }

    // MARK: действия

    func toggleList() {
        pinned.toggle()
        apply { $0.setList(open: pinned) }
    }

    func collapse() {
        pinned = false
        apply { $0.collapse() }
    }

    func hover(_ inside: Bool) {
        hoverTask?.cancel()
        guard !pinned else { return }
        if inside {
            hoverTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                self?.apply { $0.setList(open: true) }
            }
        } else {
            hoverTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard !Task.isCancelled else { return }
                self?.apply { $0.setList(open: false) }
            }
        }
    }

    func rowTapped(_ session: Session) {
        if session.status == .waitingPermission, session.queue.contains(where: \.cardable) {
            apply { $0.openCards(forSession: session.sessionId) }
            return
        }
        SessionJumper.open(session)
        hub.markViewed(sessionId: session.sessionId)
    }

    func jump(to session: Session) {
        SessionJumper.open(session)
        apply { $0.dismissCard() }
    }

    /// Крест в строке: сессию во вкладке терминала закрыть вместе со вкладкой, иначе только убрать с острова (она вернётся
    /// со своим следующим событием). С острова убираем сразу, не дожидаясь, пока процесс завершится.
    func close(_ session: Session) {
        SessionCloser.close(session)
        hub.forget(sessionId: session.sessionId)
    }

    func decide(allow: Bool) {
        guard let card = presenter.currentCard else { return }
        let id = card.request.requestId
        hub.decide(requestId: id, allow: allow) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply { $0.requestClosed(id) } }
        }
    }

    func dismissCard() { apply { $0.dismissCard() } }

    // MARK: закреплённые значки

    // MARK: вкладки левой панели

    var tab: IslandTab {
        IslandTab.resolve(stored: Settings.islandTab, hasPins: Settings.showsPinnedRow && !(icons?.prefs.pinned.isEmpty ?? true))
    }

    func select(_ tab: IslandTab) {
        Settings.islandTab = tab.rawValue
        objectWillChange.send()
        updateSampling()
    }

    /// Показания и команды нужны, только пока их вкладка на экране.
    private func isShowing(_ wanted: IslandTab) -> Bool { isListShown && !showsLyrics && tab == wanted }

    private var isListShown: Bool { presenter.mode == .list && geometry != nil }
    /// Текст стоит на месте вкладок.
    private var showsLyrics: Bool { isLyricsOpen && presenter.mediaActive }

    private func updateSampling() {
        // Сердечко — только у «Яндекс Музыки» и только пока плеер на экране.
        if isListShown, presenter.mediaActive, !MacStatsModel.isScreenOff, let nowPlaying, let app = mediaSourceApp,
           app.bundleIdentifier == LikeButton.bundleId {
            like.show(pid: app.processIdentifier, title: nowPlaying.title)
        } else {
            like.stop()
        }
        // Запрос — только за тем, что сейчас на экране: свёрнутый остров в сеть не ходит.
        if isListShown, showsLyrics, Settings.allowsLyrics, !MacStatsModel.isScreenOff, let nowPlaying { lyrics.show(nowPlaying) } else { lyrics.stop() }
        if isShowing(.mac) { mac.start { [weak self] in self?.isShowing(.mac) == true } }
        if isShowing(.widgets), widgetsTask == nil {
            widgetsTask = Task { [weak self] in
                while self?.isShowing(.widgets) == true {
                    if !MacStatsModel.isScreenOff { self?.dock?.refreshIslandCommands() }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
                self?.widgetsTask = nil
            }
        }
    }

    /// Старые сессии, которые не работают и не ждут, — кандидаты на закрытие; остальные и всё ими запущенное не трогаются.
    func openCleaner() {
        cleaner.open { [weak self] in
            var result = CleanerModel.Sessions()
            guard let self else { return result }
            for session in self.presenter.sessions where session.pid > 1 {
                if session.status == .done || session.status == .idle {
                    result.idle.append((session.pid, "\(self.label(for: session).title) · \(session.project)"))
                } else {
                    result.busy.insert(session.pid)
                }
            }
            return result
        }
    }

    func toggleLyrics() {
        isLyricsOpen.toggle()
        objectWillChange.send()
        updateSampling()
    }

    func allowLyrics() {
        Settings.allowsLyrics = true
        objectWillChange.send()
        updateSampling()
    }

    func setClipboardEnabled(_ on: Bool) {
        Settings.keepsClipboard = on
        if on { clipboard.start() } else { clipboard.stop() }
        objectWillChange.send()
    }

    func startClipboardIfEnabled() {
        if Settings.keepsClipboard { clipboard.start() }
    }

    /// Открыть свой виджет в окне программы; пустой номер — просто вкладка «Свои».
    func editWidget(_ id: String) {
        collapse()
        dock?.focus = .command(id)
        dock?.onShowWindow?()
    }

    /// Нажать закреплённый значок (спрятанный сворачиванием — после возврата значков).
    func pressPinned(_ entry: MenuBarEntry) { icons?.press(entry) { [weak self] in self?.collapse() } }

    // MARK: ответ на вопрос Claude

    private var currentQuestions: [AskQuestion]? { presenter.currentCard?.request.questions }

    /// Нажат вариант. Вопрос с одним ответом: ответ принят, дальше следующий вопрос или отправка. С несколькими: отметка.
    func askPick(_ label: String) {
        guard !ask.sending, let questions = currentQuestions, ask.index < questions.count else {
            Self.askLog.notice("ask: нажатие проигнорировано (отправка идёт или вопросов нет)")
            return
        }
        let question = questions[ask.index]
        guard question.options.contains(where: { $0.label == label }) else { return }
        clearAskNotice()
        Self.askLog.notice("ask: вариант нажат, вопрос \(self.ask.index + 1, privacy: .public) из \(questions.count, privacy: .public), несколько ответов: \(question.multiSelect, privacy: .public)")
        if question.multiSelect {
            var chosen = ask.picks[question.question] ?? []
            if let i = chosen.firstIndex(of: label) { chosen.remove(at: i) } else { chosen.append(label) }
            ask.picks[question.question] = chosen
            askChanged(resize: false)
        } else {
            ask.picks[question.question] = [label]
            askAdvance()
        }
    }

    /// «Далее» / «Готово» у вопроса с несколькими ответами.
    func askNext() {
        guard !ask.sending, let questions = currentQuestions, ask.index < questions.count,
              !(ask.picks[questions[ask.index].question] ?? []).isEmpty else { return }
        clearAskNotice()
        askAdvance()
    }

    func askBack() {
        guard !ask.sending, ask.index > 0 else { return }
        ask.index -= 1
        askChanged(resize: true)
    }

    private func askAdvance() {
        guard let questions = currentQuestions else { return }
        if ask.index + 1 < questions.count {
            ask.index += 1
            askChanged(resize: true)
        } else {
            submitAsk()
        }
    }

    private func submitAsk() {
        guard let card = presenter.currentCard else { return }
        let id = card.request.requestId
        ask.sending = true
        Self.askLog.notice("ask: ответ отправлен хабу")
        hub.answer(requestId: id, picks: ask.picks) { [weak self] delivered in
            MainActor.assumeIsolated {
                guard let self else { return }
                Self.askLog.notice("ask: ответ доставлен мосту: \(delivered, privacy: .public)")
                if delivered {
                    self.apply { $0.requestClosed(id) }
                } else {
                    // Не доставлено: запрос уже закрыт (карточку снимет само закрытие) или выбор не подошёл. Говорим об этом на карточке
                    // и начинаем вопросы заново: молчаливое «ничего не произошло» хуже любой надписи.
                    self.ask = AskDraft(requestId: self.ask.requestId, notice: "Не удалось передать ответ Claude. Ответьте в терминале.")
                    self.askChanged(resize: true)
                }
            }
        }
    }

    /// Надпись о недоставленном ответе живёт до первого нажатия; высота карточки считалась с ней, поэтому после снятия надписи
    /// карточку надо пересчитать, иначе под вариантами остаётся пустая полоса.
    private func clearAskNotice() {
        guard ask.notice != nil else { return }
        ask.notice = nil
        askChanged(resize: true)
    }

    private func askChanged(resize: Bool) {
        if resize { recomputeLayout() }
        withAnimation(Look.reduceMotion ? nil : .easeOut(duration: 0.15)) { objectWillChange.send() }
        if resize { onLayoutChange?() }
    }

    /// Закрыть все карточки (сон, пропал экран с вырезом): диалоги остаются в терминалах.
    func releaseCards() {
        hub.releaseAllCards()
    }

    // MARK: внутреннее

    private func apply(_ change: (inout IslandPresenter) -> Void) {
        var next = presenter
        change(&next)
        let before = visibleKey(presenter, labels: labels)
        let opensList = presenter.mode != .list && next.mode == .list
        presenter = next
        if next.mode == .list { usage = readUsage() }
        if opensList { watchUsage() }
        if opensList, let icons {
            icons.message = nil
            icons.refreshIfStale()
        }
        if ask.requestId != next.currentCardId {
            ask = AskDraft(requestId: next.currentCardId)
        }
        recomputeLayout()
        if next.mode != .list { cleaner.islandClosed() }
        if CommandLine.arguments.contains("--debug") {
            FileHandle.standardError.write(Data("[island] mode=\(next.mode) summary=\"\(next.summaryText)\" sessions=\(next.sessions.map { "\($0.project):\($0.status):\($0.hostApp ?? "-")" })\n".utf8))
        }
        // Вид перерисовываем, только если изменилось то, что на нём видно в текущем режиме.
        if visibleKey(next, labels: labels) != before {
            // Смена содержимого (свёрнуто → список → карточка) плавно растворяется; фигуру двигает панель.
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.18)) {
                objectWillChange.send()
            }
            onLayoutChange?()
        }
    }

    private func readUsage() -> ClaudeUsage? {
        ClaudeUsage.load(from: Paths.usagePath)?.current(now: Date().timeIntervalSince1970)
    }

    /// Пока список раскрыт, лимиты перечитываются: строка статуса присылает их по ходу работы.
    private func watchUsage() {
        usageTask?.cancel()
        usageTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, !Task.isCancelled, self.presenter.mode == .list else { return }
                let next = self.readUsage()
                guard next != self.usage else { continue }
                self.usage = next
                self.recomputeLayout()
                self.objectWillChange.send()
                self.onLayoutChange?()
            }
        }
    }

    /// Всё, что видно на экране в текущем режиме (в свёрнутом виде это только сводка, в списке — строки, на карточке — запрос).
    private func visibleKey(_ p: IslandPresenter, labels: [String: SessionLabel]) -> [String] {
        switch p.mode {
        case .hidden:
            return ["hidden"]
        case .collapsed:
            return ["collapsed", "\(ears.style)", "\(ears.leftWidth)", "\(ears.rightWidth)", "\(p.mediaActive)", "\(p.isKeepingAwake)"]
                + p.summaryParts.map { "\($0.status.rawValue):\($0.text)" }
        case .list:
            return ["list", "\(p.mediaActive)", "\(p.isKeepingAwake)", String(describing: usage)] + p.sessions.map {
                "\($0.sessionId)|\(String(describing: labels[$0.sessionId]))|\($0.status.rawValue)|\($0.currentAction)|\($0.hostApp ?? "")|\($0.queue.count)"
            }
        case .card(let id):
            let session = p.currentCard?.session
            return ["card", id, session?.sessionId ?? "", String(describing: labels[session?.sessionId ?? ""]), "\(p.queuedBehindCurrent)", session?.hostApp ?? ""]
        }
    }

    /// События идут потоком (каждый вызов инструмента — два): копим и перерисовываем не чаще раза в 40 мс.
    private func enqueue(_ sessions: [Session]) {
        pendingSessions = sessions
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000)
            self?.flushPending()
        }
    }

    private func flushPending() {
        flushTask?.cancel()
        flushTask = nil
        guard let sessions = pendingSessions else { return }
        pendingSessions = nil
        let newLabels = SessionStore.displayLabels(sessions)
        if newLabels != labels {
            labels = newLabels          // сначала подписи, чтобы вид собрался с актуальными названиями
        }
        apply { $0.update(sessions: sessions) }
        if CommandLine.arguments.contains("--debug-open-list"), !sessions.isEmpty, !pinned { toggleList() }
    }

    private func sessionDone(_ session: Session) {
        guard Settings.soundEnabled, !isWatching(session) else { return }
        NSSound(named: "Tink")?.play()
    }
}

/// Свободное место по сторонам выреза (nil — вдоволь).
struct Space: Equatable {
    var left: CGFloat?
    var right: CGFloat?

    /// Совпадает с точностью до пары пунктов (замеры слегка гуляют).
    func same(as other: Space) -> Bool {
        func eq(_ a: CGFloat?, _ b: CGFloat?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (x?, y?): return abs(x - y) < 2
            default: return false
            }
        }
        return eq(left, other.left) && eq(right, other.right)
    }
}
