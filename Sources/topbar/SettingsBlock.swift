import AppKit
import SwiftUI

/// Блок «Системных настроек»: скруглённая подложка цвета блока с тонкой обводкой. Цвета — системные, тема — как у окна.
struct SettingsBlock<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
    }
}

/// Строка блока: подпись слева, управление справа, волосяная линия сверху у всех, кроме первой.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var note: String? = nil
    var isFirst = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            if !isFirst { Divider().padding(.leading, 12) }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let note { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 40)
        }
    }
}

/// Пояснение под блоком — мелко и серым.
struct SettingsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.top, 5).padding(.bottom, 10)
    }
}

/// Заголовок над блоком.
struct SettingsCaption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 2).padding(.top, 12).padding(.bottom, 6)
    }
}

/// Полупрозрачная подложка боковой панели, как в «Системных настройках».
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
