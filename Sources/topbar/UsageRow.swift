import SwiftUI
import TopbarCore

/// Верхний ряд раскрытого острова: сколько израсходовано от лимитов Claude и когда они обнулятся.
struct UsageRow: View {
    let usage: ClaudeUsage
    /// В узкой панели (сессий нет, списка нет) счётчики стоят друг под другом: в ряд два не влезают.
    var isStacked = false

    var body: some View {
        let m = IslandListLayout.self
        if isStacked {
            VStack(spacing: 0) {
                Group { meters }.frame(height: m.usageLine)
            }
            .padding(.bottom, m.usageGap)
        } else {
            HStack(spacing: 18) { meters }
                .padding(.horizontal, 14)
                .frame(height: m.usageRow)
        }
    }

    @ViewBuilder private var meters: some View {
        if let window = usage.fiveHour { meter("5 часов", window) }
        if let window = usage.sevenDay { meter("Неделя", window) }
    }

    private func meter(_ title: String, _ window: ClaudeUsage.Window) -> some View {
        let color: Color = switch window.level {
        case .normal: Color(red: 0.35, green: 0.65, blue: 1.0)
        case .high: Color(red: 1.0, green: 0.70, blue: 0.25)
        case .critical: Look.removed
        }
        let reset = window.resetText(now: Date().timeIntervalSince1970)
        return HStack(spacing: 6) {
            // Друг под другом полоски начинаются с одного места.
            Text(title).foregroundStyle(Look.muted).fixedSize().frame(width: isStacked ? 48 : nil, alignment: .leading)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(color).frame(width: space.size.width * min(window.used, 100) / 100)
                }
            }
            .frame(height: 4)
            Text(window.percentText).fontWeight(.semibold).monospacedDigit().fixedSize()
                .frame(width: isStacked ? 32 : nil, alignment: .trailing)
            // Подписи целиком, а полоска берёт что осталось: у недели срок длиннее, и он обрезался.
            Text(reset).foregroundStyle(Look.muted).fixedSize().frame(minWidth: isStacked ? 72 : nil, alignment: .trailing)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Лимит Claude, \(title.lowercased()): израсходовано \(window.percentText), \(reset)")
    }
}
