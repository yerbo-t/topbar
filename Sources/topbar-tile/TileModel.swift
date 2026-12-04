import AppKit
import TopbarCore

/// Состояние значка: настройки из файла и таймер, переживающий перезапуск программы.
@MainActor
final class TileModel: ObservableObject {
    @Published private(set) var config: SystemDockTileConfig
    @Published private(set) var timer = DockTimer()
    @Published private(set) var now = Date().timeIntervalSince1970
    var onChange: () -> Void = {}
    private let configPath: String
    private var clock: Timer?
    private static let timerKey = "timer"
    /// Кончившийся давно таймер (Mac был выключен) отмечается молча.
    private static let lateSignal: Double = 60

    init(configPath: String) {
        self.configPath = configPath
        config = TileConfigFile.load(configPath) ?? SystemDockTileConfig(kind: .timer, name: "Таймер")
    }

    func restore() {
        if config.kind == .timer, let data = UserDefaults.standard.data(forKey: Self.timerKey),
           let saved = try? JSONDecoder().decode(DockTimer.self, from: data) {
            timer = saved
        }
        run()
    }

    func reload() {
        if let new = TileConfigFile.load(configPath) { config = new }
        onChange()
    }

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
