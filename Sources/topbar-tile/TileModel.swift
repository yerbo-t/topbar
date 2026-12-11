import AppKit
import TopbarCore

/// Состояние значка: настройки из файла, сообщения topbar, движение и таймер, переживающий перезапуск программы.
@MainActor
final class TileModel: ObservableObject {
    /// Меняются настройки — topbar пересобирает пакет и запускает значок заново.
    let config: SystemDockTileConfig
    @Published private(set) var timer = DockTimer()
    @Published private(set) var now = Date().timeIntervalSince1970
    @Published private(set) var state = TileState()
    private(set) var artwork: NSImage?
    /// 0…1 — волна вокруг числа ждущих сессий; nil — волны сейчас нет.
    private(set) var pulse: Double?
    /// Расход лимита, до которого кольцо уже доросло.
    private(set) var shownLimit = 0.0
    /// Высота полосок под музыку, 0…1.
    private(set) var bars: [Double] = [0.5, 0.9, 0.35, 0.7]
    var onChange: () -> Void = {}

    private let configPath: String
    private var clock: Timer?
    private var motion: Timer?
    private var motionStart = 0.0
    private var limitStart = 0.0
    private var areScreensAsleep = false
    private static let timerKey = "timer"
    /// Кончившийся давно таймер (Mac был выключен) отмечается молча.
    private static let lateSignal: Double = 60
    private static let pulseLength = 1.8
    /// После первых волн — по одной изредка: сессия может ждать часами.
    private static let firstPulses = 5.0
    private static let pulsePause = 12.0

    init(configPath: String) {
        self.configPath = configPath
        config = TileConfigFile.load(configPath) ?? SystemDockTileConfig(kind: .timer, name: "Таймер")
    }

    func restore() {
        if config.kind == .timer, let data = UserDefaults.standard.data(forKey: Self.timerKey),
           let saved = try? JSONDecoder().decode(DockTimer.self, from: data) {
            timer = saved
        }
        readState()
        run()
        let center = NSWorkspace.shared.notificationCenter
        for (name, isAsleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.areScreensAsleep = isAsleep; self?.move() }
            }
        }
    }

    // MARK: сообщения topbar

    /// Папка значков: состояние одно на всех и лежит рядом с ними.
    private var root: URL { URL(fileURLWithPath: configPath).deletingLastPathComponent().deletingLastPathComponent() }

    func readState() {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(TileState.fileName)),
              let next = try? JSONDecoder().decode(TileState.self, from: data), next != state else { return }
        let previous = state
        state = next
        if next.music?.artwork != previous.music?.artwork {
            artwork = next.music?.artwork.flatMap { NSImage(contentsOf: root.appendingPathComponent($0)) }
        }
        let isMoreWaiting = waiting(next) > waiting(previous)
        if isMoreWaiting || limit(next) != limit(previous) { motionStart = Date().timeIntervalSince1970 }
        limitStart = shownLimit
        move()
        onChange()
    }

    private func waiting(_ state: TileState) -> Int { state.urgent.map { $0.state == .waitingPermission ? $0.count : 0 } ?? 0 }
    private func limit(_ state: TileState) -> Double { (state.limits?.fiveHour ?? state.limits?.sevenDay)?.used ?? 0 }

    // MARK: движение

    /// Часы движения идут, только пока двигаться есть чему.
    private func move() {
        motion?.invalidate()
        motion = nil
        let isStill = areScreensAsleep || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
        let interval: Double? = switch config.kind {
        case .claude where waiting(state) > 0: 1.0 / 20
        case .limits where shownLimit != limit(state): 1.0 / 20
        case .music where state.music?.isPlaying == true: 1.0 / 8
        default: nil
        }
        guard !isStill, let interval else {
            pulse = nil
            shownLimit = limit(state)
            return
        }
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        next.tolerance = interval / 5
        RunLoop.main.add(next, forMode: .common)
        motion = next
    }

    private func step() {
        let passed = Date().timeIntervalSince1970 - motionStart
        switch config.kind {
        case .claude:
            let burst = Self.pulseLength * Self.firstPulses
            let turn = passed < burst ? passed.truncatingRemainder(dividingBy: Self.pulseLength)
                : (passed - burst).truncatingRemainder(dividingBy: Self.pulsePause) - (Self.pulsePause - Self.pulseLength)
            let next = turn >= 0 ? turn / Self.pulseLength : nil
            pulse = next
            // Между волнами рисунок стоит: до следующей часы не нужны.
            if next == nil { rest(for: -turn) }
        case .limits:
            let part = min(1, passed / 0.9)
            shownLimit = limitStart + (limit(state) - limitStart) * (1 - pow(1 - part, 3))
            if part == 1 { move() }
        case .music:
            bars = bars.indices.map { 0.15 + 0.85 * abs(sin(passed * (2.1 + Double($0) * 0.83) + Double($0) * 1.7)) }
        default: break
        }
        onChange()
    }

    private func rest(for seconds: Double) {
        motion?.invalidate()
        let next = Timer(timeInterval: max(0.05, seconds), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.move() } }
        RunLoop.main.add(next, forMode: .common)
        motion = next
    }

    /// Доля минуты на секундомере: кольцо проходит круг за минуту.
    var stopwatchTurn: Double {
        switch timer.state {
        case .counting(let start): (max(0, now - start) / 60).truncatingRemainder(dividingBy: 1)
        case .countPaused(let elapsed): (elapsed / 60).truncatingRemainder(dividingBy: 1)
        default: 0
        }
    }

    // MARK: таймер

    func start(minutes: Int) { change { $0.start(seconds: Double(minutes * 60), now: Date().timeIntervalSince1970) } }
    func startStopwatch() { change { $0.startStopwatch(now: Date().timeIntervalSince1970) } }
    func reset() { change { $0.reset() } }
    func togglePause() {
        change { timer in
            let now = Date().timeIntervalSince1970
            if timer.isPaused { timer.resume(now: now) } else { timer.pause(now: now) }
        }
    }

    func open(_ app: DockApp) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    private func change(_ body: (inout DockTimer) -> Void) {
        body(&timer)
        save()
        run()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(timer), forKey: Self.timerKey) }

    /// Часы идут, только пока на значке меняются цифры.
    private func run() {
        clock?.invalidate()
        clock = nil
        tick()
        onChange()
        switch timer.state {
        case .running, .counting:
            let clock = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(clock, forMode: .common)
            self.clock = clock
        default: break
        }
    }

    private func tick() {
        let shown = timer.text(now: now)
        now = Date().timeIntervalSince1970
        var late = 0.0
        if case .running(let end) = timer.state { late = now - end }
        let hasEnded = timer.tick(now: now)
        if hasEnded {
            clock?.invalidate()
            save()
            if late < Self.lateSignal {
                NSSound(named: "Glass")?.play()
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
        if hasEnded || timer.text(now: now) != shown { onChange() }
    }
}
