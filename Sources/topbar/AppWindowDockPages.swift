import AppKit
import SwiftUI
import TopbarCore
import UniformTypeIdentifiers

/// Разделы своего Dock: сверху переключатель и профиль, под ними образец, ниже сам раздел.
struct DockPages: View {
    @ObservedObject var window: AppWindowModel
    let controller: DockController
    @ObservedObject var model: DockModel
    let section: AppSection
    @StateObject private var metrics = DockMetrics()
    @State private var installed: [DockApp] = []
    @State private var query = ""

    private static let previewWidth: CGFloat = 640

    var body: some View {
        VStack(spacing: 10) {
            header
            preview
            switch section {
            case .dockApps: apps
            case .dockGroups: groups
            case .dockRow: row
            default: style
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            let home = NSHomeDirectory()
            // Названия — те, что показывает Finder (на языке системы), а не имена файлов.
            installed = InstalledApps.scan(["/Applications", "/Applications/Utilities", "/System/Applications",
                                            "/System/Applications/Utilities", home + "/Applications"])
                .map { DockApp(bundleId: $0.bundleId, path: $0.path, name: (FileManager.default.displayName(atPath: $0.path) as NSString).deletingPathExtension) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            model.refreshRunning()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            DockSwitch(isOwn: controller.isEnabled, systemTitle: "Системный", ownTitle: "Свой") { own in
                window.perform { window.menu.useOwnDock(own) }
            }
            .frame(width: 190)
            Spacer()
            Picker("Профиль", selection: Binding(get: { model.book.activeId }, set: { model.selectProfile($0) })) {
                ForEach(model.book.profiles) { Text($0.name).tag($0.id) }
            }
            .frame(maxWidth: 240)
            TextField("Название профиля", text: Binding(get: { model.book.active.name }, set: { model.renameProfile(model.book.activeId, to: $0) }))
                .textFieldStyle(.roundedBorder).frame(width: 140)
            Button { model.addProfile() } label: { Image(systemName: "plus") }.help("Новый профиль — копия этого")
                .accessibilityLabel("Новый профиль из этого")
            Button { confirmRemoval() } label: { Image(systemName: "trash") }.help("Удалить профиль")
                .disabled(model.book.profiles.count < 2).accessibilityLabel("Удалить профиль")
        }
    }

    private var preview: some View {
        let row = DockSizing.measure(model.tiles, spacing: model.style.spacing, isMusicNarrow: model.style.isMusicNarrow)
        let size = DockSizing.iconSize(preferred: model.style.iconSize, units: row.units, fixed: row.fixed, available: Self.previewWidth)
        // Длинный ряд и при самых мелких значках шире окна — образец уменьшается целиком, а не обрезается.
        let scale = min(1, Self.previewWidth / max(row.units * size + row.fixed, 1))
        return DockView(model: model, metrics: metrics)
            // Место под подписи в образце не нужно.
            .padding(.top, 10 - DockView.labelHeight)
            .allowsHitTesting(false)
            .fixedSize()
            .scaleEffect(scale)
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: size + 32)
        .background(LinearGradient(colors: [Color(red: 0.1, green: 0.16, blue: 0.55), Color(red: 0.28, green: 0.16, blue: 0.45)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onAppear { metrics.iconSize = size }
        .onChange(of: size) { _, new in metrics.iconSize = new }
        .accessibilityLabel("Как выглядит ваш Dock")
    }

    // MARK: приложения

    private var apps: some View {
        VStack(spacing: 8) {
            search
            appList(isOn: { model.isInRow($0) }) { app, on in
                if on { model.pin(app) } else { model.unpin(app) }
            }
            Text("Отмеченные стоят в Dock этого профиля.").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var search: some View {
        TextField("Поиск приложений…", text: $query).textFieldStyle(.roundedBorder)
    }

    private func appList(isOn: @escaping (DockApp) -> Bool, set: @escaping (DockApp, Bool) -> Void) -> some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(InstalledApps.matching(query, in: installed), id: \.bundleId) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: model.icon(path: app.path)).resizable().frame(width: 28, height: 28)
                        Text(app.name)
                        Spacer()
                        Toggle(app.name, isOn: Binding(get: { isOn(app) }, set: { set(app, $0) })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(isOn(app) ? 0.09 : 0.03)))
                }
            }
        }
    }

    // MARK: группы

    private var groups: some View {
        let selected = model.groups.first { $0.id == model.editedGroupId } ?? model.groups.first
        return VStack(spacing: 8) {
            HStack {
                if let selected {
                    Picker("Группа", selection: Binding(get: { selected.id }, set: { model.editedGroupId = $0 })) {
                        ForEach(model.groups, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    .frame(maxWidth: 220)
                    TextField("Название группы", text: Binding(get: { selected.name }, set: { model.renameGroup(selected.id, to: $0) }))
                        .textFieldStyle(.roundedBorder).frame(width: 160)
                    Button("Расформировать") { model.ungroup(selected.id) }
                }
                Spacer()
                Button("Новая группа") { model.editedGroupId = model.addGroup() }
            }
            if let selected {
                search
                appList(isOn: { app in selected.apps.contains { $0.bundleId == app.bundleId } }) { app, on in
                    if on { model.group(app, into: selected.id) } else { model.removeFromGroup(app) }
                }
            } else {
                ContentUnavailableView("Групп пока нет", systemImage: "folder",
                                       description: Text("Группа собирает несколько приложений в одну ячейку Dock."))
            }
        }
    }

    // MARK: ряд и виджеты

    private var row: some View {
        Form {
            Section("Виджеты и разделители") {
                widgetToggle("Музыка: обложка, название и кнопки", .music)
                if model.items.contains(.music) {
                    Toggle("Музыка узким значком (кнопки — по щелчку)", isOn: Binding(get: { model.style.isMusicNarrow }, set: { model.style.isMusicNarrow = $0 }))
                }
                widgetToggle("Дата: щелчок открывает Календарь", .date)
                widgetToggle("Таймер и секундомер", .timer)
                widgetToggle("События: ближайшее из Календаря (нужен доступ)", .events)
                widgetToggle("Погода (город вписывается ниже)", .weather)
                if model.items.contains(.weather) { WeatherCityPicker(weather: model.weather) }
                HStack {
                    Button("Разделитель") { model.addSpacer() }
                    Button("Папка…") { pickFolder() }
                    Button("Другое приложение…") { pickApp() }
                    Spacer()
                }
                Button("Перенести заново из системного Dock") { confirmImport() }
            }
            Section("Порядок (в самом Dock значки можно и перетаскивать)") {
                ForEach(model.items) { item in itemRow(item) }
            }
        }
        .formStyle(.grouped)
    }

    private func widgetToggle(_ title: String, _ widget: DockItem) -> some View {
        Toggle(title, isOn: Binding(get: { model.items.contains(widget) }, set: { model.setWidget(widget, $0) }))
    }

    private func itemRow(_ item: DockItem) -> some View {
        HStack {
            switch item {
            case .app(let app):
                Image(nsImage: model.icon(path: app.path)).resizable().frame(width: 18, height: 18)
                Text(app.name)
            case .folder(let path):
                Image(systemName: "folder")
                Text(FileManager.default.displayName(atPath: path))
            case .spacer:
                Image(systemName: "arrow.left.and.right")
                Text("Разделитель")
            case .music:
                Image(systemName: "music.note")
                Text("Музыка")
            case .date:
                Image(systemName: "calendar")
                Text("Дата")
            case .timer:
                Image(systemName: "timer")
                Text("Таймер")
            case .events:
                Image(systemName: "calendar.badge.clock")
                Text("События")
            case .weather:
                Image(systemName: "cloud.sun")
                Text("Погода")
            case .group(let group):
                Image(systemName: "square.grid.2x2")
                Text("\(group.name) · \(group.apps.count)")
            }
            Spacer()
            Button { step(item.id, by: -1) } label: { Image(systemName: "chevron.up") }.accessibilityLabel("Выше")
            Button { step(item.id, by: 1) } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Ниже")
            Button { model.remove(item.id) } label: { Image(systemName: "minus.circle") }.accessibilityLabel("Убрать")
        }
        .buttonStyle(.borderless)
    }

    private func step(_ id: String, by offset: Int) {
        guard let index = model.items.firstIndex(where: { $0.id == id }), model.items.indices.contains(index + offset) else { return }
        model.move(id, onto: model.items[index + offset].id)
    }

    // MARK: вид

    private var style: some View {
        Form {
            slider("Размер значков", \.iconSize, DockStyle.iconSizes)
            slider("Промежуток", \.spacing, DockStyle.spacings)
            slider("Скругление", \.cornerRadius, DockStyle.cornerRadii)
            Toggle("Стекло, как у системного Dock", isOn: Binding(get: { model.style.isGlass }, set: { model.style.isGlass = $0 }))
            if !model.style.isGlass {
                slider("Плотность подложки", \.opacity, DockStyle.opacities)
                ColorPicker("Цвет подложки", selection: tint, supportsOpacity: false)
            }
            Toggle("Виден всегда (лежит поверх окон)", isOn: Binding(get: { model.style.isAlwaysVisible }, set: { model.style.isAlwaysVisible = $0 }))
            Button("Вид по умолчанию") { model.style = DockStyle() }
        }
        .formStyle(.grouped)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<DockStyle, Double>, _ range: ClosedRange<Double>) -> some View {
        Slider(value: Binding(get: { model.style[keyPath: key] }, set: { model.style[keyPath: key] = $0 }), in: range) { Text(title) }
    }

    private var tint: Binding<Color> {
        Binding {
            let rgb = DockStyle.rgb(model.style.tint) ?? (0, 0, 0)
            return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            model.style.tint = String(format: "#%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
        }
    }

    // MARK: окна выбора

    private func confirm(_ title: String, _ text: String, _ button: String, then: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Отмена")
        Dialog.show(alert) { if $0 == .alertFirstButtonReturn { then() } }
    }

    private func confirmRemoval() {
        let profile = model.book.active
        confirm("Удалить профиль «\(profile.name)»?", "Его ряд и вид пропадут. Приложения на Mac останутся на месте.", "Удалить") {
            model.removeProfile(profile.id)
        }
    }

    private func confirmImport() {
        confirm("Заменить ряд этого профиля?", "Он станет таким же, как в системном Dock: группы, разделители и виджеты пропадут.", "Заменить") {
            model.importFromSystemDock(SystemDock.preferences())
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        Dialog.pick(panel) { urls in for url in urls { model.addApp(at: url) } }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        Dialog.pick(panel) { urls in if let url = urls.first { model.addFolder(path: url.path) } }
    }
}
