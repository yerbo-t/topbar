import SwiftUI
import TopbarCore

/// Вкладка «Буфер»: щелчок по строке копирует её снова.
struct ClipboardTabView: View {
    @ObservedObject var clipboard: ClipboardModel
    let onEnable: () -> Void

    var body: some View {
        if !Settings.keepsClipboard {
            note("История буфера выключена. Она хранится только в памяти и пропадает при выходе.", button: "Включить", action: onEnable)
        } else if clipboard.isDenied {
            note("macOS запретила topbar читать буфер обмена. Разрешается в Системных настройках, «Конфиденциальность и безопасность».")
        } else if clipboard.history.items.isEmpty {
            note("Скопируйте что-нибудь — текст появится здесь.")
        } else {
            VStack(alignment: .leading, spacing: 5) {
                // Возраст строк идёт, и пока ничего не копируют.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(spacing: 5) {
                        ForEach(clipboard.history.items) { item in
                            Row(item: item, now: context.date.timeIntervalSince1970) { clipboard.copy(item) }
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text("Щелчок копирует снова").font(.system(size: 11)).foregroundStyle(Look.muted)
                    Spacer()
                    Button("Очистить") { clipboard.clear() }.buttonStyle(QuietButtonStyle(compact: true))
                }
            }
        }
    }

    private func note(_ text: String, button: String? = nil, action: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 8) {
            Text(text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let button { Button(button, action: action).buttonStyle(QuietButtonStyle(compact: true)) }
        }
        .font(.system(size: 12))
        .foregroundStyle(Look.muted)
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }

    private struct Row: View {
        let item: ClipboardHistory.Item
        let now: Double
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    Text(ClipboardHistory.preview(item.text)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(ClipboardHistory.ageText(item.time, now: now)).font(.system(size: 11)).foregroundStyle(Look.muted).fixedSize()
                }
                .font(.system(size: 12))
                .foregroundStyle(Color(white: hovering ? 0.97 : 0.86))
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering ? 0.14 : 0.06)))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityHint("Скопировать снова")
        }
    }
}
