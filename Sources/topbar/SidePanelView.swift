import SwiftUI
import TopbarCore

/// Панель слева в раскрытом списке: плеер, под ним закреплённые значки. Без сессий в ней же стоят лимиты Claude, «Не спать» и
/// «Свернуть»: списка с его шапкой нет.
struct SidePanelView: View {
    @ObservedObject var model: IslandViewModel
    let showsCollapse: Bool

    var body: some View {
        let m = IslandListLayout.self
        let hasPins = model.pinnedRowCount > 0
        VStack(alignment: .leading, spacing: 0) {
            // Сессий нет — списка справа нет, и лимиты Claude переезжают сюда.
            if showsCollapse, let usage = model.usage { UsageRow(usage: usage, isStacked: true) }
            if model.presenter.mediaActive { PlayerView(model: model) }
            if model.presenter.mediaActive, hasPins {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.vertical, (m.dividerHeight - 1) / 2)
            }
            if let icons = model.icons, hasPins {
                PinTilesView(icons: icons, onPress: { model.pressPinned($0) }, onEdit: { model.onEditPins?() })
            }
            if showsCollapse {
                HStack(spacing: 6) {
                    Spacer()
                    AwakeButton(model: model)
                    Button("Свернуть") { model.collapse() }.buttonStyle(QuietButtonStyle(compact: true))
                }
                .frame(height: m.collapseRow, alignment: .bottom)
            }
        }
        .padding(m.sidePad)
        .frame(width: m.sideWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.051, green: 0.055, blue: 0.071)))   // #0d0e12
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }
}
