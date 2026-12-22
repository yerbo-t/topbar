import AppKit
import SwiftUI
import TopbarCore
import UniformTypeIdentifiers

/// Раздел «Dock»: профили, ряд текущего и то, что в него можно поставить.
struct DockPage: View {
    @ObservedObject var window: AppWindowModel
    @ObservedObject var dock: SystemDockController
    @ObservedObject var tiles: SystemDockTiles
    @State private var installed: [DockApp] = []
    @State private var query = ""
    @State private var shelf = Shelf.apps
    @State private var groupId: String?
    /// Что сейчас перетаскивают: подсвечивается место, куда оно встанет.
    @State private var dropId: String?
    /// Профиль, над которым держат перетаскиваемый профиль.
    @State private var profileDropId: String?

    private enum Shelf: String, CaseIterable { case apps = "Программы", widgets = "Виджеты", groups = "Группы", commands = "Свои", folders = "Папки" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                profileList.frame(width: 180)
                detail
            }
            footer
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
        .onAppear { take(dock.focus) }
        .onChange(of: dock.focus) { _, focus in take(focus) }
        .onAppear {
            dock.readRow()
            let home = NSHomeDirectory()
            // Названия — те, что показывает Finder (на языке системы), а не имена файлов.
            installed = InstalledApps.scan(["/Applications", "/Applications/Utilities", "/System/Applications",
                                            "/System/Applications/Utilities", home + "/Applications"])
                .map { DockApp(bundleId: $0.bundleId, path: $0.path, name: (FileManager.default.displayName(atPath: $0.path) as NSString).deletingPathExtension) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    /// Значок попросил открыть нужную вкладку. Какой свой виджет выбрать, решает уже вкладка «Свои».
    private func take(_ focus: SystemDockController.Focus?) {
        switch focus {
        case .widgets: shelf = .widgets; dock.focus = nil
        case .command: shelf = .commands
        case nil: break
        }
    }

    /// Справа — выбранный профиль: его настройки, ряд и то, что в ряд можно поставить.
    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            profileSettings
            row
            shelves.padding(.top, 14).padding(.bottom, 8)
            Group {
                switch shelf {
                case .apps: apps
                case .widgets: widgets
                case .groups: groups
                case .commands: DockCommandEditor(dock: dock, commands: dock.commands)
                case .folders: folders
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: профили

    private var profileList: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsBlock(padding: 4) {
                ScrollView {
                    VStack(spacing: 2) { ForEach(dock.book.profiles) { profileRow($0) } }
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 0) {
                Button { dock.addProfile() } label: { Image(systemName: "plus").frame(width: 26, height: 22).contentShape(Rectangle()) }
                    .help("Новый профиль — копия текущего: дальше убираешь лишнее")
                    .accessibilityLabel("Новый профиль")
                Divider().frame(height: 14)
                Button { confirmRemoval() } label: { Image(systemName: "minus").frame(width: 26, height: 22).contentShape(Rectangle()) }
                    .disabled(dock.book.profiles.count < 2)
                    .help("Удалить выбранный профиль")
                    .accessibilityLabel("Удалить профиль")
            }
            .buttonStyle(.borderless)
        }
    }

    /// Не `Button`: строку перетаскивают, а перенос с кнопки не начинается.
    private func profileRow(_ profile: SystemDockProfile) -> some View {
        let isActive = profile.id == dock.book.activeId
        return HStack(spacing: 8) {
            Circle().fill(isActive ? Color.white : Color(tile: profile.color)).frame(width: 9, height: 9)
            Text(profile.name.isEmpty ? "Без названия" : profile.name).lineLimit(1)
            Spacer(minLength: 4)
            if dock.areShortcutsOn, dock.book.profiles.count > 1, let keys = dock.book.shortcut(of: profile.id) {
                Text(keys).font(.system(size: 11)).foregroundStyle(isActive ? Color.white.opacity(0.75) : Color.secondary)
            }
        }
        .foregroundStyle(isActive ? Color.white : Color.primary)
        .padding(.horizontal, 8).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Color.accentColor : .clear))
        .overlay { if profileDropId == profile.id { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .contentShape(Rectangle())
        .onTapGesture { dock.select(profile.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { dock.select(profile.id) }
        .accessibilityAction(named: "Выше") { stepProfile(profile, by: -1) }
        .accessibilityAction(named: "Ниже") { stepProfile(profile, by: 1) }
        .contextMenu {
            Button("Выше") { stepProfile(profile, by: -1) }
            Button("Ниже") { stepProfile(profile, by: 1) }
        }
        .draggable(Self.profileDragPrefix + profile.id)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, id.hasPrefix(Self.profileDragPrefix) else { return false }
            dock.moveProfile(String(id.dropFirst(Self.profileDragPrefix.count)), onto: profile.id)
            return true
        } isTargeted: { profileDropId = $0 ? profile.id : (profileDropId == profile.id ? nil : profileDropId) }
    }

    /// Профиль переносят той же строкой, что и значок ряда: приставка не даёт одному упасть на место другого.
    private static let profileDragPrefix = "profile:"

    private func stepProfile(_ profile: SystemDockProfile, by offset: Int) {
        let profiles = dock.book.profiles
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }), profiles.indices.contains(index + offset) else { return }
        dock.moveProfile(profile.id, onto: profiles[index + offset].id)
    }

    private var profileSettings: some View {
        SettingsBlock {
            SettingsRow(title: "Название", isFirst: true) {
                TextField("Название профиля", text: Binding(get: { dock.book.active.name }, set: { dock.renameProfile(dock.book.activeId, to: $0) }))
                    .textFieldStyle(.roundedBorder).frame(width: 170).labelsHidden()
            }
            SettingsRow(title: "Размер значков") {
                Slider(value: Binding(get: { min(max(dock.book.active.size ?? 64, SystemDockProfiles.sizes.lowerBound), SystemDockProfiles.sizes.upperBound) },
                                      set: { size in dock.edit { $0.active.size = size.rounded() } }), in: SystemDockProfiles.sizes) { Text("Размер значков") }
                    .frame(width: 170).labelsHidden()
            }
            if dock.book.profiles.count > 1 {
                SettingsRow(title: "Профиль с клавиатуры", note: "Control+Option+1 — первый в списке, дальше по порядку") {
                    Toggle("Профиль с клавиатуры", isOn: $dock.areShortcutsOn).toggleStyle(.switch).labelsHidden()
                }
            }
        }
    }

    // MARK: ряд

    private var row: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCaption("Ряд")
            SettingsBlock(padding: 10) {
                // Высота задана числом строк (в ширину колонки входит десять значков): сама сетка её занижает, и третья строка
                // рисовалась поверх пояснения. Выше трёх строк ряд не растёт, иначе полке не остаётся места.
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40, maximum: 40), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(dock.book.active.entries) { entry in cell(entry) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(height: CGFloat(min(max((dock.book.active.entries.count + 9) / 10, 1), 3)) * 46 - 6)
            }
            SettingsFootnote("Перетащи значок, чтобы переставить, щёлкни — чтобы убрать. Dock обновится, когда закончишь.")
        }
    }

    private func cell(_ entry: DockEntry) -> some View {
        // Не `Button`: перенос с кнопки не начинается.
        EntryIcon(entry: entry).frame(width: 40, height: 40)
        .overlay(alignment: .leading) { if dropId == entry.id { Capsule().fill(Color.accentColor).frame(width: 3).offset(x: -4) } }
        .contentShape(Rectangle())
        .onTapGesture { dock.edit { $0.removeEntry(entry.id) } }
        .help(entry.name)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { dock.edit { $0.removeEntry(entry.id) } }
        .accessibilityLabel(entry.name)
        .accessibilityHint("Убрать из профиля")
        .accessibilityAction(named: "Левее") { step(entry, by: -1) }
        .accessibilityAction(named: "Правее") { step(entry, by: 1) }
        .contextMenu {
            Button("Левее") { step(entry, by: -1) }
            Button("Правее") { step(entry, by: 1) }
            Button("Убрать из профиля") { dock.edit { $0.removeEntry(entry.id) } }
        }
        .draggable(entry.id) { EntryIcon(entry: entry).frame(width: 40, height: 40) }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, dock.book.contains(id) else { return false }
            dock.edit { $0.move(id, onto: entry.id) }
            return true
        } isTargeted: { dropId = $0 ? entry.id : (dropId == entry.id ? nil : dropId) }
    }

    private func step(_ entry: DockEntry, by offset: Int) {
        let entries = dock.book.active.entries
        guard let index = entries.firstIndex(of: entry), entries.indices.contains(index + offset) else { return }
        dock.edit { $0.move(entry.id, onto: entries[index + offset].id) }
    }

    // MARK: что поставить

    /// Кнопки, а не системный `Picker`: нажатие его сегмента через «Универсальный доступ» ничего не меняет.
    private var shelves: some View {
        HStack(spacing: 2) {
            ForEach(Shelf.allCases, id: \.self) { item in
                Button { shelf = item } label: {
                    Text(item.rawValue).frame(maxWidth: .infinity).frame(height: 22)
                        .background {
                            if shelf == item {
                                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(shelf == item ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
    }

    private var apps: some View {
        VStack(spacing: 8) {
            search
            appList(isOn: { dock.book.contains(DockEntry.app($0).id) }) { app, on in toggle(.app(app), on) }
        }
    }

    private var search: some View { TextField("Поиск программ…", text: $query).textFieldStyle(.roundedBorder) }

    private func appList(isOn: @escaping (DockApp) -> Bool, set: @escaping (DockApp, Bool) -> Void) -> some View {
        let found = InstalledApps.matching(query, in: installed)
        return ScrollView {
            SettingsBlock {
                LazyVStack(spacing: 0) {
                    ForEach(found, id: \.bundleId) { app in
                        choice(app.name, isOn: isOn(app), isFirst: app.bundleId == found.first?.bundleId, set: { set(app, $0) }) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 24, height: 24)
                        }
                    }
                }
            }
        }
    }

    /// Строка-переключатель: отмеченное стоит в ряду.
    private func choice(_ title: String, note: String? = nil, isOn: Bool, isFirst: Bool, offSymbol: String = "circle", set: @escaping (Bool) -> Void, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 0) {
            if !isFirst { Divider().padding(.leading, 46) }
            Button { set(!isOn) } label: {
                HStack(spacing: 10) {
                    icon()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).lineLimit(1)
                        if let note { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isOn ? "checkmark.circle.fill" : offSymbol).font(.system(size: 16))
                        .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.6))
                }
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: note == nil ? 38 : 50, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private func toggle(_ entry: DockEntry, _ on: Bool) { dock.edit { on ? $0.insert(entry) : $0.removeEntry(entry.id) } }

    /// Что виджету нужно от владельца (доступ к календарю, город) — под плитками: над ними оно сдвигало плитку
    /// из-под только что нажавшего курсора. Включили такой виджет — полка сама докручивает до настройки;
    /// полка прокручивается, а окно не растёт.
    private var widgets: some View {
        let hasEvents = dock.book.contains(DockEntry.widget(.events).id)
        let hasWeather = dock.book.contains(DockEntry.widget(.weather).id)
        return ScrollViewReader { shelf in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    widgetGrid
                    if hasEvents { CalendarAccessRow(calendar: dock.calendar).id(DockWidget.events.tileId) }
                    if hasWeather { WeatherCityPicker(weather: dock.weather).id(DockWidget.weather.tileId) }
                }
            }
            .onChange(of: hasEvents) { _, isOn in if isOn { reveal(DockWidget.events.tileId, in: shelf) } }
            .onChange(of: hasWeather) { _, isOn in if isOn { reveal(DockWidget.weather.tileId, in: shelf) } }
        }
    }

    private func reveal(_ id: String, in shelf: ScrollViewProxy) {
        // Строка появляется в этом же проходе: прокрутка к ней — в следующем.
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.25)) { shelf.scrollTo(id, anchor: .bottom) } }
    }

    private var widgetGrid: some View {
        SettingsBlock {
            ForEach(DockWidget.single, id: \.tileId) { widget in
                choice(widget.name, note: widget.note, isOn: dock.book.contains(DockEntry.widget(widget).id), isFirst: widget == DockWidget.single.first,
                       set: { toggle(.widget(widget), $0) }) {
                    WidgetBadge(widget: widget).frame(width: 28, height: 28)
                }
            }
            choice("Промежуток", note: "Пустое место между значками. Можно несколько", isOn: false, isFirst: false, offSymbol: "plus.circle",
                   set: { _ in dock.edit { $0.insert(.spacer(number: .random(in: 1...UInt32.max))) } }) {
                Image(systemName: "arrow.left.and.right").frame(width: 28, height: 28)
            }
        }
    }

    private var groups: some View {
        let all = dock.book.groups
        let selected = all.first { $0.id == groupId } ?? all.first
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let selected {
                    Picker("Группа", selection: Binding(get: { selected.id }, set: { groupId = $0 })) { ForEach(all, id: \.id) { Text($0.name).tag($0.id) } }
                        .labelsHidden().frame(maxWidth: 200)
                }
                Spacer()
                Button("Новая группа") {
                    let group = DockGroup(id: UUID().uuidString, name: "Группа", apps: [])
                    groupId = group.id
                    dock.edit { $0.insert(.widget(.group(group))) }
                }
            }
            if let selected {
                // Во вторую строку: в правой части страницы ряд из четырёх управлений не помещается.
                HStack(spacing: 8) {
                    TextField("Название группы", text: Binding(get: { selected.name }, set: { name in if name != selected.name { dock.edit { $0.update(DockGroup(id: selected.id, name: name, apps: selected.apps)) } } }))
                        .textFieldStyle(.roundedBorder).frame(width: 200)
                    Spacer()
                    let isInRow = dock.book.contains(DockEntry.widget(.group(selected)).id)
                    Button(isInRow ? "Убрать из профиля" : "Поставить в профиль") { toggle(.widget(.group(selected)), !isInRow) }
                }
                search
                appList(isOn: { app in selected.apps.contains { $0.bundleId == app.bundleId } }) { app, on in
                    let apps = selected.apps.filter { $0.bundleId != app.bundleId } + (on ? [app] : [])
                    dock.edit { $0.update(DockGroup(id: selected.id, name: selected.name, apps: apps)) }
                }
            } else {
                ContentUnavailableView("Групп пока нет", systemImage: "square.grid.2x2", description: Text("Группа держит несколько программ на одном значке Dock."))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var folders: some View {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let usual = ["Downloads", "Documents", "Desktop"].map { home.appendingPathComponent($0).path }
        let inRow = dock.book.active.entries.compactMap { if case .folder(let path) = $0.kind { path } else { nil } }
        return ScrollView { VStack(alignment: .leading, spacing: 8) {
            let paths = inRow + usual.filter { !inRow.contains($0) }
            SettingsBlock {
                ForEach(paths, id: \.self) { path in
                    choice(FileManager.default.displayName(atPath: path), isOn: inRow.contains(path), isFirst: path == paths.first, set: { toggle(.folder(path), $0) }) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 24, height: 24)
                    }
                }
            }
            Button("Другая папка…") { pickFolder() }
        } }
    }

    // MARK: низ

    private var footer: some View {
        HStack(spacing: 12) {
            if let failure = tiles.failure {
                Text(failure).foregroundStyle(.red)
            } else if !dock.canEdit {
                Text("Не получилось прочитать ряд Dock, поэтому менять его пока нельзя.").foregroundStyle(.orange)
            } else {
                Text("Запущенная программа видна в Dock, даже если её нет в профиле. В полноэкранном режиме меняй профиль правой кнопкой по значку «Профиль».")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if dock.isManaging { Button("Вернуть Dock как было…") { confirmRestore() } }
        }
        .font(.system(size: 11))
    }

    private func confirm(_ title: String, _ text: String, _ button: String, then: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Отмена")
        Dialog.show(alert) { if $0 == .alertFirstButtonReturn { then() } }
    }

    private func confirmRemoval() {
        let profile = dock.book.active
        confirm("Удалить профиль «\(profile.name)»?", "Dock перейдёт к соседнему профилю. Программы на Mac останутся на месте.", "Удалить") { dock.removeProfile(profile.id) }
    }

    private func confirmRestore() {
        confirm("Вернуть Dock как было?", "Ряд и размер значков станут такими, какими были до первой правки в topbar. Профили, группы и виджеты в Dock пропадут.", "Вернуть") {
            dock.restoreOriginal()
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        Dialog.pick(panel) { urls in if let url = urls.first { toggle(.folder(url.path), true) } }
    }
}

/// Значок места в ряду.
private struct EntryIcon: View {
    let entry: DockEntry

    var body: some View {
        switch entry.kind {
        case .app(let app): file(app.path)
        case .folder(let path): file(path)
        case .widget(let widget): WidgetBadge(widget: widget).padding(4)
        case .spacer: RoundedRectangle(cornerRadius: 8).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3])).padding(.horizontal, 14).padding(.vertical, 6)
        case .other: Image(systemName: "doc").font(.system(size: 22)).foregroundStyle(.secondary)
        }
    }

    private func file(_ path: String) -> some View { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() }
}

/// Виджет в окне программы: упрощённый рисунок, живой — только в Dock.
private struct WidgetBadge: View {
    let widget: DockWidget
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            // Как живые значки вида «А»: тёмная плашка в тёмной теме, белая в светлой.
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).fill(scheme == .dark ? Color(tile: "#2c2d33") : .white)
                .overlay { if scheme != .dark { RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5) } }
                .overlay { Image(systemName: look.symbol).resizable().scaledToFit().frame(width: side * 0.54, height: side * 0.54).foregroundStyle(look.color) }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var look: (symbol: String, color: Color) {
        switch widget {
        case .profile: ("rectangle.stack.fill", .blue)
        case .claude: ("bubble.left.and.exclamationmark.bubble.right.fill", .orange)
        case .limits: ("gauge.with.needle", .green)
        case .timer: ("timer", .orange)
        case .music: ("music.note", .pink)
        case .events: ("calendar", .red)
        case .weather: ("cloud.sun.fill", .cyan)
        case .group: ("square.grid.2x2.fill", .teal)
        case .command(let command): ("terminal.fill", Color(tile: command.color))
        }
    }
}

private extension DockWidget {
    var note: String {
        switch self {
        case .profile: "Текущий профиль. Щелчок — выбрать другой"
        case .claude: "Сколько сессий ждёт тебя. Пульсирует, пока ждут"
        case .limits: "Расход за пять часов. Щелчок — и неделя"
        case .timer: "Отсчёт и секундомер прямо на значке"
        case .music: "Обложка и пауза. Полоски двигаются, пока играет"
        case .events: "Минуты до ближайшей встречи. Щелчок — неделя"
        case .weather: "Небо и градусы. Оживает, когда погода меняется"
        case .group(let group): "Программ: \(group.apps.count)"
        case .command(let command): command.command.isEmpty ? "Команда не задана" : "Обновляется раз в \(DockCommand.intervalName(command.interval))"
        }
    }
}

extension Color {
    init(tile hex: String) {
        self = TileColor(hex: hex).map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .gray
    }
}
