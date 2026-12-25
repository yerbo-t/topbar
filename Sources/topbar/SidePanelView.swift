import SwiftUI
import TopbarCore

/// Панель слева в раскрытом списке: плеер, лимиты Claude и вкладки. Без сессий в ней же стоят «Не спать» и «Свернуть»:
/// списка с его шапкой нет.
struct SidePanelView: View {
    @ObservedObject var model: IslandViewModel
    let showsCollapse: Bool

    var body: some View {
        let m = IslandListLayout.self
        let layout = model.listLayout
        let hasPlayer = model.presenter.mediaActive
        SidePanelContent(cleaner: model.cleaner) {
            VStack(alignment: .leading, spacing: 0) {
                if layout.limitsInPanel, !hasPlayer, let usage = model.usage { UsageRow(usage: usage, isStacked: true) }
                if hasPlayer { PlayerView(model: model) }
                if layout.limitsInPanel, hasPlayer, let usage = model.usage {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.vertical, (m.limitsRule - 1) / 2)
                    UsageRow(usage: usage, isStacked: true)
                }
                if model.isLyricsOpen, hasPlayer {
                    LyricsView(model: model, lyrics: model.lyrics)
                        .padding(.top, 10)
                        .frame(height: m.tabsHeight + layout.tabHeight, alignment: .top)
                        .clipped()
                } else {
                    tabs
                    tabContent
                        .frame(height: layout.tabHeight, alignment: .top)
                        .clipped()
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
        }
        .padding(m.sidePad)
        .frame(width: m.sideWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.051, green: 0.055, blue: 0.071)))   // #0d0e12
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(IslandTab.allCases, id: \.self) { tab in
                let selected = model.tab == tab
                Button { model.select(tab) } label: {
                    Text(tab.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Color.white : Look.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(selected ? 0.16 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
        .padding(.top, 10).padding(.bottom, 8)
        .frame(height: IslandListLayout.tabsHeight)
    }

    @ViewBuilder private var tabContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            switch model.tab {
            case .icons:
                if let icons = model.icons {
                    IconsTabView(icons: icons, onPress: { model.pressPinned($0) }, onEdit: { model.onEditPins?() })
                }
            case .mac:
                MacTabView(stats: model.mac) { model.openCleaner() }
            case .clipboard:
                ClipboardTabView(clipboard: model.clipboard) { model.setClipboardEnabled(true) }
            case .widgets:
                if let dock = model.dock {
                    WidgetsTabView(dock: dock, commands: dock.commands) { model.editWidget($0) }
                }
            }
        }
    }
}

/// Вкладка «Значки»: плитки закреплённых, а когда их нет — почему.
private struct IconsTabView: View {
    @ObservedObject var icons: MenuBarListModel
    let onPress: (MenuBarEntry) -> Void
    let onEdit: () -> Void

    var body: some View {
        if icons.pinnedRow.isEmpty {
            VStack(spacing: 8) {
                Text(reason).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button("Настроить значки", action: onEdit).buttonStyle(QuietButtonStyle(compact: true))
            }
            .font(.system(size: 12))
            .foregroundStyle(Look.muted)
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
        } else {
            PinTilesView(icons: icons, onPress: onPress, onEdit: onEdit)
        }
    }

    private var reason: String {
        if !Settings.showsPinnedRow { return "Закреплённые значки на острове выключены в настройках." }
        if !MenuBarItemsProvider.isTrusted { return "Чтобы видеть значки строки меню, нужен «Универсальный доступ»." }
        if icons.prefs.pinned.isEmpty { return "Закрепите значки булавкой — они встанут сюда." }
        return "Закреплённых значков сейчас нет в строке меню."
    }
}

/// Открытый чистильщик занимает всю панель; отдельный вид следит за его состоянием.
private struct SidePanelContent<Content: View>: View {
    @ObservedObject var cleaner: CleanerModel
    @ViewBuilder let content: Content

    var body: some View {
        if cleaner.state == .closed { content } else { CleanerView(cleaner: cleaner) }
    }
}
