import SwiftUI
import TopbarCore

/// Верхний ряд раскрытого острова: сколько израсходовано от лимитов Claude и когда они обнулятся.
struct UsageRow: View {
    static let height: CGFloat = 30
    let usage: ClaudeUsage

    var body: some View {
        HStack(spacing: 18) {
            if let window = usage.fiveHour { meter("5 часов", window) }
            if let window = usage.sevenDay { meter("Неделя", window) }
        }
        .padding(.horizontal, 18)
        .frame(height: Self.height)
    }

    private func meter(_ title: String, _ window: ClaudeUsage.Window) -> some View {
        let color: Color = switch window.level {
        case .normal: Color(red: 0.35, green: 0.65, blue: 1.0)
        case .high: Color(red: 1.0, green: 0.70, blue: 0.25)
        case .critical: Look.removed
        }
        let reset = window.resetText(now: Date().timeIntervalSince1970)
        return HStack(spacing: 6) {
            Text(title).foregroundStyle(Look.muted).fixedSize()
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(color).frame(width: space.size.width * min(window.used, 100) / 100)
                }
            }
            .frame(height: 4)
            Text(window.percentText).fontWeight(.semibold).monospacedDigit().fixedSize()
            // Подписи целиком, а полоска берёт что осталось: у недели срок длиннее, и он обрезался.
            Text(reset).foregroundStyle(Look.muted).fixedSize()
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Лимит Claude, \(title.lowercased()): израсходовано \(window.percentText), \(reset)")
    }
}
