import AppKit
import SwiftUI
import TopbarCore

/// Подложка из стекла: с macOS 26 — настоящее, раньше — размытие того, что под окном.
struct DockGlass: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) { return NSGlassEffectView() }
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Панель никогда не бывает ключевой: без этого размытие выглядело бы выключенным.
        view.state = .active
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            // Подписи и точки в Dock белые: без затемнения над белым окном они бледнеют.
            glass.tintColor = NSColor.black.withAlphaComponent(0.35)
        } else {
            view.layer?.cornerRadius = cornerRadius
        }
    }
}

/// Сегодняшнее число; щелчок открывает Календарь.
struct DockDateView: View {
    let size: CGFloat
    @State private var hovering = false
    private static let locale = Locale(identifier: "ru_RU")

    var body: some View {
        TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    Text(context.date.formatted(.dateTime.weekday(.abbreviated).locale(Self.locale)).uppercased())
                        .font(.system(size: max(9, size * 0.2), weight: .bold)).foregroundStyle(DockTheme.color(DockTheme.finished))
                    Text(context.date.formatted(.dateTime.day().locale(Self.locale)))
                        .font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(DockTheme.ink)
                }
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(DockTheme.paper))
            .dockTap {
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calendar.app"), configuration: NSWorkspace.OpenConfiguration())
            }
            .dockDecoration(name: context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Self.locale)),
                            isRunning: false, hovering: $hovering)
            .accessibilityLabel("Дата: \(context.date.formatted(.dateTime.day().month(.wide).locale(Self.locale))). Открыть Календарь")
        }
    }
}

/// Таймер и секундомер: щелчок открывает выбор, а когда время вышло — сбрасывает.
struct DockTimerView: View {
    static let popoverId = "timer"
    private static let minutes = [1, 5, 10, 15, 25, 30, 45, 60]
    @ObservedObject var model: DockModel
    let size: CGFloat
    /// Своё время набирается кнопками: панель Dock не берёт клавиатуру.
    @State private var custom = 20

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            face(now: context.date.timeIntervalSince1970)
                .dockTap(press)
                .accessibilityLabel(label(now: context.date.timeIntervalSince1970))
        }
        .popover(isPresented: Binding(get: { model.openPopoverId == Self.popoverId },
                                      set: { if !$0, model.openPopoverId == Self.popoverId { model.openPopoverId = nil } }), arrowEdge: .top) { choices }
    }

    private func press() {
        if model.timer.state == .finished {
            model.resetTimer()
        } else {
            model.openPopoverId = model.openPopoverId == Self.popoverId ? nil : Self.popoverId
        }
    }

    private func face(now: Double) -> some View {
        let width = size * DockSizing.timerUnits
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        let isFinished = model.timer.state == .finished
        return ZStack(alignment: .bottomLeading) {
            shape.fill(DockTheme.gradient(isFinished ? DockTheme.finished : DockTheme.timer))
            if model.timer.progress(now: now) > 0, !isFinished {
                Rectangle().fill(.white).frame(width: width * model.timer.progress(now: now), height: 3)
            }
            Group {
                switch model.timer.state {
                case .idle: Label("Таймер", systemImage: "timer").font(.system(size: max(10, size * 0.22), weight: .semibold))
                case .finished: Text("Готово").font(.system(size: max(11, size * 0.26), weight: .bold))
                case .running, .paused, .counting, .countPaused:
                    Text(model.timer.text(now: now))
                        .font(.system(size: max(11, size * 0.36), weight: .semibold)).monospacedDigit()
                        .opacity(model.timer.isPaused ? 0.55 : 1)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.white)
            .frame(width: width, height: size)
        }
        .frame(width: width, height: size)
        .clipShape(shape)
    }

    private func label(now: Double) -> String {
        switch model.timer.state {
        case .idle: "Таймер: выбрать время"
        case .finished: "Таймер: время вышло. Сбросить"
        case .running, .paused: "Таймер: осталось \(model.timer.text(now: now))"
        case .counting, .countPaused: "Секундомер: прошло \(model.timer.text(now: now))"
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Минуты").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            // Не LazyVGrid: окошко считало его высоту меньше настоящей и обрезало верх и низ.
            ForEach([Self.minutes.prefix(4), Self.minutes.suffix(4)], id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { minutes in
                        Button("\(minutes)") { start(minutes) }
                            .buttonStyle(DockChipStyle(fill: DockTheme.timerBright.opacity(0.28), isWide: true))
                            .accessibilityLabel("Запустить на \(minutes) мин")
                    }
                }
            }
            HStack(spacing: 6) {
                Stepper("Своё: \(custom) мин", value: $custom, in: 1...600).monospacedDigit()
                Button("Пуск") { start(custom) }.buttonStyle(DockChipStyle(fill: DockTheme.timerBright.opacity(0.28)))
            }
            Divider()
            Button("Секундомер") {
                model.startStopwatch()
                model.openPopoverId = nil
            }
            .buttonStyle(DockChipStyle(fill: DockTheme.timerBright, ink: DockTheme.timerInk, isWide: true))
            if model.timer.state != .idle {
                HStack(spacing: 6) {
                    Button(model.timer.isPaused ? "Продолжить" : "Пауза") { model.toggleTimerPause() }
                        .buttonStyle(DockChipStyle(isWide: true))
                    Button("Сбросить") { model.resetTimer() }.buttonStyle(DockChipStyle(isWide: true))
                }
            }
        }
        .frame(width: 210)
        .padding(14)
    }

    private func start(_ minutes: Int) {
        model.startTimer(minutes: minutes)
        model.openPopoverId = nil
    }
}
