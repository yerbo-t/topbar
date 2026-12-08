import SwiftUI
import TopbarCore

/// Раздел «Значки в системном Dock».
struct TilesPage: View {
    @ObservedObject var window: AppWindowModel
    @ObservedObject var tiles: SystemDockTiles
    @ObservedObject var model: DockModel

    var body: some View {
        let groups = SystemDockTile.groups(in: model.book)
        Form {
            Section {
                Toggle("Таймер и секундомер", isOn: Binding(get: { tiles.settings.isTimerOn }, set: { tiles.setTimer($0) }))
                ForEach(groups, id: \.id) { group in
                    Toggle("Группа «\(group.name)» · \(group.apps.count)", isOn: Binding(get: { tiles.settings.groupIds.contains(group.id) },
                                                                                        set: { tiles.setGroup(group.id, $0) }))
                        .disabled(group.apps.isEmpty)
                }
                Button(groups.isEmpty ? "Создать группу приложений…" : "Изменить группы…") { window.section = .dockGroups }
                if let failure = tiles.failure { Text(failure).foregroundStyle(.red) }
            } header: {
                Text("Что показывать")
            }
            Section("Как это устроено") {
                Text("Чтобы значок стоял на своём месте: нажмите на нём правой кнопкой в Dock → «Параметры» → «Оставить в Dock».")
                Text("Каждый значок — отдельная маленькая программа: она видна в ⌘Tab и с точкой под значком.")
                Text("В полноэкранном режиме пользуйтесь правой кнопкой: обычный щелчок уводит на рабочий стол.")
                Text("Закрыв topbar, вы закроете и значки.")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}
