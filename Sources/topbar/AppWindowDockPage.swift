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

    private enum Shelf: String, CaseIterable { case apps = "Программы", widgets = "Виджеты", groups = "Группы", commands = "Свои", folders = "Папки" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            profiles
            row
            shelves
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
            footer
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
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

    // MARK: профили

    private var profiles: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(dock.book.profiles) { profile in
                        Button { dock.select(profile.id) } label: {
                            HStack(spacing: 7) {
                                Circle().fill(Color(tile: profile.color)).frame(width: 9, height: 9)
                                Text(profile.name.isEmpty ? "Без названия" : profile.name)
                            }
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(profile.id == dock.book.activeId ? 0.2 : 0.06)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(profile.id == dock.book.activeId ? .isSelected : [])
                        .help(dock.areShortcutsOn ? dock.book.shortcut(of: profile.id) ?? "" : "")
                    }
                    Button { dock.addProfile() } label: { Label("Новый профиль", systemImage: "plus").frame(height: 30) }
                        .buttonStyle(.plain).padding(.horizontal, 8)
                        .help("Копия текущего: дальше убираешь лишнее")
                }
            }
            .scrollIndicators(.never)
            HStack(spacing: 14) {
                TextField("Название профиля", text: Binding(get: { dock.book.active.name }, set: { dock.renameProfile(dock.book.activeId, to: $0) }))
                    .textFieldStyle(.roundedBorder).frame(width: 190)
                Slider(value: Binding(get: { min(max(dock.book.active.size ?? 64, SystemDockProfiles.sizes.lowerBound), SystemDockProfiles.sizes.upperBound) },
                                      set: { size in dock.edit { $0.active.size = size.rounded() } }), in: SystemDockProfiles.sizes) { Text("Размер значков") }
                    .frame(width: 230)
                Spacer()
                if dock.book.profiles.count > 1 {
                    Toggle("⌃⌥1…9", isOn: $dock.areShortcutsOn).fixedSize()
                        .help("Профиль с клавиатуры: ⌃⌥1 — первый, ⌃⌥2 — второй и дальше по порядку")
                    Button("Удалить профиль", role: .destructive) { confirmRemoval() }
                }
            }
        }
    }

    // MARK: ряд

    private var row: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46, maximum: 46), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(dock.book.active.entries) { entry in cell(entry) }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            Text("Перетащи значок, чтобы переставить, щёлкни — чтобы убрать. Dock обновится, когда закончишь.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func cell(_ entry: DockEntry) -> some View {
        // Не `Button`: перенос с кнопки не начинается.
        EntryIcon(entry: entry).frame(width: 46, height: 46)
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
        .draggable(entry.id) { EntryIcon(entry: entry).frame(width: 46, height: 46) }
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
                    Text(item.rawValue).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(shelf == item ? 0.2 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(shelf == item ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
    }

    private var apps: some View {
        VStack(spacing: 8) {
            search
            appGrid(isOn: { dock.book.contains(DockEntry.app($0).id) }) { app, on in toggle(.app(app), on) }
        }
    }

    private var search: some View { TextField("Поиск программ…", text: $query).textFieldStyle(.roundedBorder) }

    private func appGrid(isOn: @escaping (DockApp) -> Bool, set: @escaping (DockApp, Bool) -> Void) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 6)], spacing: 6) {
                ForEach(InstalledApps.matching(query, in: installed), id: \.bundleId) { app in
                    choice(app.name, isOn: isOn(app), set: { set(app, $0) }) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 26, height: 26)
                    }
                }
            }
        }
    }

    /// Плитка-переключатель: отмеченное стоит в ряду.
    private func choice(_ title: String, note: String? = nil, isOn: Bool, set: @escaping (Bool) -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button { set(!isOn) } label: {
            HStack(spacing: 9) {
                icon()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13)).lineLimit(1)
                    if let note { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 4)
                Image(systemName: isOn ? "checkmark.circle.fill" : "plus.circle").foregroundStyle(isOn ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: note == nil ? 38 : 56, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(isOn ? 0.1 : 0.035)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 6)], spacing: 6) {
            ForEach(DockWidget.single, id: \.tileId) { widget in
                choice(widget.name, note: widget.note, isOn: dock.book.contains(DockEntry.widget(widget).id), set: { toggle(.widget(widget), $0) }) {
                    WidgetBadge(widget: widget).frame(width: 34, height: 34)
                }
            }
            choice("Промежуток", note: "Пустое место между значками. Можно несколько", isOn: false,
                   set: { _ in dock.edit { $0.insert(.spacer(number: .random(in: 1...UInt32.max))) } }) {
                Image(systemName: "arrow.left.and.right").frame(width: 34, height: 34)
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
                        .frame(maxWidth: 230)
                    TextField("Название группы", text: Binding(get: { selected.name }, set: { name in if name != selected.name { dock.edit { $0.update(DockGroup(id: selected.id, name: name, apps: selected.apps)) } } }))
                        .textFieldStyle(.roundedBorder).frame(width: 170)
                    let isInRow = dock.book.contains(DockEntry.widget(.group(selected)).id)
                    Button(isInRow ? "Убрать из профиля" : "Поставить в профиль") { toggle(.widget(.group(selected)), !isInRow) }
                }
                Spacer()
                Button("Новая группа") {
                    let group = DockGroup(id: UUID().uuidString, name: "Группа", apps: [])
                    groupId = group.id
                    dock.edit { $0.insert(.widget(.group(group))) }
                }
            }
            if let selected {
                search
                appGrid(isOn: { app in selected.apps.contains { $0.bundleId == app.bundleId } }) { app, on in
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
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 6)], spacing: 6) {
                ForEach(inRow + usual.filter { !inRow.contains($0) }, id: \.self) { path in
                    choice(FileManager.default.displayName(atPath: path), isOn: inRow.contains(path), set: { toggle(.folder(path), $0) }) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 26, height: 26)
                    }
                }
            }
            Button("Другая папка…") { pickFolder() }
        }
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

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).fill(Color(tile: "#2c2d33"))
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
