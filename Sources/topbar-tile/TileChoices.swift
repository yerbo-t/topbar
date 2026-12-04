import SwiftUI
import TopbarCore

/// Окошко по щелчку на значок: время для таймера или приложения группы.
struct TileChoices: View {
    @ObservedObject var model: TileModel
    /// Аргумент — вернуть ли вперёд прежнюю программу: после выбора приложения впереди должно быть оно.
    let close: (_ returningFocus: Bool) -> Void
    private static let minutes = [1, 5, 10, 15, 25, 30, 45, 60]

    var body: some View {
        Group {
            switch model.config.kind {
            case .timer: timer
            case .group: apps
            }
        }
        .padding(14)
        .background(.regularMaterial)
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.timer.state == .idle ? "Таймер" : model.timer.state == .finished ? "Время вышло" : model.timer.text(now: model.now))
                .font(.system(size: 20, weight: .semibold)).monospacedDigit()
            ForEach([Self.minutes.prefix(4), Self.minutes.suffix(4)], id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { minutes in
                        Button("\(minutes)") { model.start(minutes: minutes); close(true) }.frame(maxWidth: .infinity)
                            .accessibilityLabel("Запустить на \(minutes) мин")
                    }
                }
            }
            Button("Секундомер") { model.startStopwatch(); close(true) }
            if model.timer.state != .idle {
                HStack {
                    if model.timer.state != .finished {
                        Button(model.timer.isPaused ? "Продолжить" : "Пауза") { model.togglePause() }
                    }
                    Button("Сбросить") { model.reset() }
                }
            }
        }
        .controlSize(.large)
        .frame(width: 220)
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.config.name).font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 8), count: min(4, max(1, model.config.apps.count))), spacing: 10) {
                ForEach(model.config.apps, id: \.bundleId) { app in
                    Button { model.open(app); close(false) } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 48, height: 48)
                            Text(app.name).font(.system(size: 11)).lineLimit(1)
                        }
                        .frame(width: 76).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fixedSize()
    }
}
