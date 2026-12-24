import SwiftUI
import TopbarCore

/// Вкладка «Виджеты»: ответы своих команд, отмеченных «Показывать на острове». Щелчок запускает команду сейчас.
struct WidgetsTabView: View {
    @ObservedObject var dock: SystemDockController
    @ObservedObject var commands: DockCommands
    let onEdit: (String) -> Void

    var body: some View {
        let shown = dock.islandCommands
        VStack(alignment: .leading, spacing: 6) {
            ForEach(shown) { command in
                Card(command: command, result: commands.results[command.id]) { commands.run(command) }
            }
            if shown.isEmpty {
                Text("Отметьте у своего виджета «Показывать на острове» — его ответ встанет сюда.")
                    .font(.system(size: 12)).foregroundStyle(Look.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.top, 16)
            }
            HStack {
                Spacer()
                Button(shown.isEmpty ? "Настроить виджеты" : "Изменить") { onEdit(shown.first?.id ?? "") }
                    .buttonStyle(QuietButtonStyle(compact: true))
                Spacer()
            }
        }
    }

    private struct Card: View {
        let command: DockCommand
        let result: TileState.CommandResult?
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            let face = result.map(\.lines).flatMap { $0.isEmpty ? nil : CommandOutput.face($0) }
            Button(action: action) {
                HStack(spacing: 9) {
                    Circle().fill(Color(tile: command.color)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.name).font(.system(size: 12)).lineLimit(1)
                        // Ошибка важнее второй строки ответа: прежнее число рядом с ней уже старое.
                        if let note = result?.failure ?? (result?.isRunning == true ? "Выполняется…" : face?.note) {
                            Text(note).font(.system(size: 11)).lineLimit(2)
                                .foregroundStyle(result?.failure == nil ? Look.muted : Look.removed)
                        }
                    }
                    Spacer(minLength: 6)
                    Text(face?.main ?? "—").font(.system(size: 15, weight: .bold)).monospacedDigit().lineLimit(1)
                        .minimumScaleFactor(0.7).opacity(result?.failure == nil ? 1 : 0.45)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(hovering ? 0.14 : 0.06)))
                .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("Запустить сейчас")
            .accessibilityHint("Запустить команду сейчас")
        }
    }
}
