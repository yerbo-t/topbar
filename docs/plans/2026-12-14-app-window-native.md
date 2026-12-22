# Окно topbar в духе «Системных настроек» — план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Цель:** окно программы выглядит как родные «Системные настройки», следует теме macOS, страница Dock — вариант «Б» (профили списком, перетаскиваются).

**Устройство:** логика — одна новая функция ядра (`moveProfile`) с тестом; остальное — вид в `Sources/topbar`: общий вид блока, оболочка окна, страница Dock, остальные страницы, общие строки. Поведение кнопок и перетаскивания не меняется.

**Стек:** Swift 6, SwiftUI + AppKit, XCTest (только `TopbarCore`).

Спека — `docs/specs/2026-12-14-app-window-native.md`, макет — `docs/specs/2026-12-14-app-window-native.html`, правила — `.claude/rules/dock.md` («Окно программы»). Ветка — `feat/app-window-native` (от main 0.3.6).

## Файлы

- Изменить `Sources/TopbarCore/SystemDockProfiles.swift` — `moveProfile(_:onto:)`.
- Тест `Tests/TopbarCoreTests/SystemDockProfilesTests.swift`.
- Изменить `Sources/topbar/SystemDockController.swift` — `moveProfile(_:onto:)` без перезапуска Dock.
- Создать `Sources/topbar/SettingsBlock.swift` — вид блока «Системных настроек» и подложка боковой панели (одно место для цветов окна).
- Изменить `Sources/topbar/AppWindow.swift` — тема системы, боковая панель, заголовок в полосе окна.
- Изменить `Sources/topbar/AppWindowDockPage.swift` — вариант «Б».
- Изменить `Sources/topbar/DockCommandEditor.swift`, `CalendarAccessRow.swift`, `WeatherCityPicker.swift` — блоки и системные цвета, раскладка под узкую правую часть (~490 пт).
- Изменить `Sources/topbar/AppWindowPages.swift` — «Значки сверху» блоками, пояснения под блоками.
- Изменить `Sources/topbar/MenuBarListView.swift` (`MenuBarRow`) и `MenuBarListController.swift` — системные цвета, панель значков явно тёмная.

---

### Задача 1: перестановка профилей в ядре

**Файлы:** `Sources/TopbarCore/SystemDockProfiles.swift`, `Tests/TopbarCoreTests/SystemDockProfilesTests.swift`

- [x] **Шаг 1: тест**

В `SystemDockProfilesTests` после `testShortcutDigitPicksProfileByOrder`:

```swift
    func testMovedProfileTakesTheShortcutOfItsNewPlace() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        book.add(id: "3", name: "Созвоны", size: nil)
        book.moveProfile("3", onto: "main")
        XCTAssertEqual(book.profiles.map(\.id), ["3", "main", "2"])
        XCTAssertEqual(book.shortcut(of: "3"), "⌃⌥1")
        XCTAssertEqual(book.activeId, "3")
        book.moveProfile("3", onto: "2")
        XCTAssertEqual(book.profiles.map(\.id), ["main", "2", "3"])
    }

    func testMovingAnUnknownProfileChangesNothing() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        book.moveProfile("нет", onto: "main")
        book.moveProfile("2", onto: "нет")
        XCTAssertEqual(book.profiles.map(\.id), ["main", "2"])
    }
```

- [x] **Шаг 2: убедиться, что не собирается**

`swift test --filter SystemDockProfilesTests` → ошибка «value of type 'SystemDockProfiles' has no member 'moveProfile'».

- [x] **Шаг 3: функция**

В `SystemDockProfiles` после `rename`:

```swift
    /// Поставить профиль на место другого. Номер ⌃⌥ идёт за местом; активный профиль не меняется.
    public mutating func moveProfile(_ id: String, onto target: String) {
        guard let from = profiles.firstIndex(where: { $0.id == id }), let to = profiles.firstIndex(where: { $0.id == target }) else { return }
        profiles.insert(profiles.remove(at: from), at: to)
    }
```

- [x] **Шаг 4:** `swift test --filter SystemDockProfilesTests` → все зелёные.
- [x] **Шаг 5: коммит** `git add Sources/TopbarCore/SystemDockProfiles.swift Tests/TopbarCoreTests/SystemDockProfilesTests.swift && git commit -m "feat(dock): profiles can be reordered; the shortcut follows the place"`

### Задача 2: перестановка из окна

**Файлы:** `Sources/topbar/SystemDockController.swift`

- [x] **Шаг 1:** после `renameProfile` добавить (порядок на ряд не влияет — Dock не перезапускается; сочетания перерегистрирует `didSet` у `book`):

```swift
    /// Порядок профилей на ряд не влияет: Dock не перезапускаем.
    func moveProfile(_ id: String, onto target: String) {
        guard id != target else { return }
        readRow()
        guard canEdit else { return }
        startManaging()
        book.moveProfile(id, onto: target)
        save()
    }
```

- [x] **Шаг 2:** `swift build` → «Build complete».
- [x] **Шаг 3: коммит** `git add Sources/topbar/SystemDockController.swift && git commit -m "feat(dock): reorder profiles from the window without restarting the Dock"`

### Задача 3: блок «Системных настроек»

**Файлы:** создать `Sources/topbar/SettingsBlock.swift`

- [x] **Шаг 1:** файл:

```swift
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
            .padding(.horizontal, 12).frame(minHeight: 40)
        }
    }
}

/// Пояснение под блоком — мелко и серым.
struct SettingsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 10)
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
```

- [x] **Шаг 2:** `swift build`.
- [x] **Шаг 3: коммит** `git add Sources/topbar/SettingsBlock.swift && git commit -m "feat(window): settings block, row and footnote in system colours"`

### Задача 4: оболочка окна

**Файлы:** `Sources/topbar/AppWindow.swift`

- [x] **Шаг 1:** в `show` удалить `win.appearance = NSAppearance(named: .darkAqua)`.
- [x] **Шаг 2:** `AppWindowView.body` — без `.preferredColorScheme(.dark)`, заголовок на уровне «светофора», фон окна системный:

```swift
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                // Полоса заголовка окна прозрачна: заголовок страницы стоит в ней, на уровне «светофора».
                Text(model.section.title).font(.system(size: 15, weight: .semibold))
                    .frame(height: 52).padding(.horizontal, 20)
                page.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.width, height: Self.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }
```

- [x] **Шаг 3:** `sidebar` — вставка с материалом, без надписи «topbar» (её место у «светофора»), выбранная строка — `Color.primary.opacity(0.1)`, значок раздела по-прежнему белый на цветной плашке:

```swift
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading("Экран")
            row(.dock)
            row(.menuBar)
            row(.island)
            heading("Программа")
            row(.claude)
            row(.general)
            Spacer()
        }
        .padding(.horizontal, 10).padding(.top, 40)
        .frame(width: Self.sidebarWidth)
        .background(SidebarMaterial())
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
        .padding(8)
    }
```

и в `row` заменить `Color.white.opacity(0.12)` на `Color.primary.opacity(0.1)`; `heading` — `.foregroundStyle(.tertiary)` вместо `.secondary`. `sidebarWidth` оставить 220 (вместе с отступом 8 — ширина под вставку).

- [x] **Шаг 4:** `swift build`; коммит `git add Sources/topbar/AppWindow.swift && git commit -m "feat(window): follows the system theme; native sidebar inset, page title in the title bar"`

### Задача 5: страница Dock — профили списком

**Файлы:** `Sources/topbar/AppWindowDockPage.swift`

- [x] **Шаг 1:** `body` — два столбца: слева `profileList` (180), справа прокручиваемый `detail`; низ — `footer` во всю ширину:

```swift
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                profileList.frame(width: 180)
                detail
            }
            footer
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
        // onAppear / onChange — без изменений
    }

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
```

- [x] **Шаг 2:** `profileList` вместо полосы «таблеток». Строка — не `Button` (её перетаскивают): щелчок выбирает, перенос ставит на место другой:

```swift
    @State private var profileDropId: String?

    private var profileList: some View {
        VStack(spacing: 6) {
            SettingsBlock(padding: 4) {
                ScrollView {
                    VStack(spacing: 2) { ForEach(dock.book.profiles) { profileRow($0) } }
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 0) {
                Button { dock.addProfile() } label: { Image(systemName: "plus").frame(width: 26, height: 22) }
                    .help("Новый профиль — копия текущего: дальше убираешь лишнее")
                    .accessibilityLabel("Новый профиль")
                Divider().frame(height: 14)
                Button { confirmRemoval() } label: { Image(systemName: "minus").frame(width: 26, height: 22) }
                    .disabled(dock.book.profiles.count < 2)
                    .accessibilityLabel("Удалить профиль")
                Spacer()
            }
            .buttonStyle(.borderless)
        }
    }

    private func profileRow(_ profile: SystemDockProfile) -> some View {
        let isActive = profile.id == dock.book.activeId
        return HStack(spacing: 8) {
            Circle().fill(isActive ? Color.white : Color(tile: profile.color)).frame(width: 9, height: 9)
            Text(profile.name.isEmpty ? "Без названия" : profile.name).lineLimit(1)
            Spacer(minLength: 4)
            if dock.areShortcutsOn, let keys = dock.book.shortcut(of: profile.id) {
                Text(keys).font(.system(size: 11)).foregroundStyle(isActive ? .white.opacity(0.75) : .secondary)
            }
        }
        .foregroundStyle(isActive ? .white : .primary)
        .padding(.horizontal, 8).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Color.accentColor : .clear))
        .overlay(alignment: .top) { if profileDropId == profile.id { Capsule().fill(Color.accentColor).frame(height: 3).offset(y: -2) } }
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
        .draggable("profile:" + profile.id)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, id.hasPrefix("profile:") else { return false }
            dock.moveProfile(String(id.dropFirst("profile:".count)), onto: profile.id)
            return true
        } isTargeted: { profileDropId = $0 ? profile.id : (profileDropId == profile.id ? nil : profileDropId) }
    }

    private func stepProfile(_ profile: SystemDockProfile, by offset: Int) {
        let profiles = dock.book.profiles
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }), profiles.indices.contains(index + offset) else { return }
        dock.moveProfile(profile.id, onto: profiles[index + offset].id)
    }
```

Перенос значка ряда принимает только id из ряда (`dock.book.contains(id)`): строка «profile:…» туда не пройдёт, и наоборот — проверено префиксом.

- [x] **Шаг 3:** `profileSettings` вместо `HStack` под «таблетками»:

```swift
    private var profileSettings: some View {
        SettingsBlock {
            SettingsRow(title: "Название", isFirst: true) {
                TextField("Название профиля", text: Binding(get: { dock.book.active.name }, set: { dock.renameProfile(dock.book.activeId, to: $0) }))
                    .textFieldStyle(.roundedBorder).frame(width: 170).labelsHidden()
            }
            SettingsRow(title: "Размер значков") {
                Slider(value: Binding(get: { min(max(dock.book.active.size ?? 64, SystemDockProfiles.sizes.lowerBound), SystemDockProfiles.sizes.upperBound) },
                                      set: { size in dock.edit { $0.active.size = size.rounded() } }), in: SystemDockProfiles.sizes)
                    .frame(width: 170).labelsHidden()
            }
            if dock.book.profiles.count > 1 {
                SettingsRow(title: "Профиль с клавиатуры", note: "⌃⌥1 — первый профиль в списке, ⌃⌥2 — второй и дальше по порядку") {
                    Toggle("", isOn: $dock.areShortcutsOn).toggleStyle(.switch).labelsHidden()
                }
            }
        }
    }
```

- [x] **Шаг 4:** `row` — сетка ряда в `SettingsBlock(padding: 10)` с заголовком «Ряд» (полужирный, `.padding(.top, 14).padding(.bottom, 6)`), подпись — `SettingsFootnote("Перетащи значок, чтобы переставить, щёлкни — чтобы убрать. Dock обновится, когда закончишь.")`. `cell`, `step`, перенос — без изменений. `LazyVGrid` ряда остаётся (это окно, не окошко значка).

- [x] **Шаг 5:** `shelves` — вид системного сегментного переключателя, по-прежнему кнопками:

```swift
    private var shelves: some View {
        HStack(spacing: 2) {
            ForEach(Shelf.allCases, id: \.self) { item in
                Button { shelf = item } label: {
                    Text(item.rawValue).padding(.horizontal, 12).frame(height: 22)
                        .background {
                            if shelf == item {
                                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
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
```

- [x] **Шаг 6:** `choice` — строка блока вместо плитки; сетки `appGrid`, `widgetGrid`, папки — один столбец в `SettingsBlock`:

```swift
    private func choice(_ title: String, note: String? = nil, isOn: Bool, isFirst: Bool, set: @escaping (Bool) -> Void, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 0) {
            if !isFirst { Divider().padding(.leading, 48) }
            Button { set(!isOn) } label: {
                HStack(spacing: 10) {
                    icon()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).lineLimit(1)
                        if let note { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 16))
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
```

`appGrid` → `ScrollView { SettingsBlock { LazyVStack(spacing: 0) { ForEach(Array(matching.enumerated()), id: \.element.bundleId) { index, app in choice(..., isFirst: index == 0, ...) } } } }` — поиск остаётся полем над блоком (`TextField` `.roundedBorder`). Значки программ 24 × 24, виджета — `WidgetBadge` 30 × 30. `widgetGrid` — то же со строкой «Промежуток» последней. Папки — то же, «Другая папка…» под блоком.

- [x] **Шаг 7:** `groups` — в две строки, чтобы влезло в ~490 пт: первая — `Picker` групп (`.labelsHidden()`, ширина 200) и «Новая группа» справа; вторая — поле названия (ширина 200) и «Поставить/Убрать из профиля». Список программ группы — тем же `appGrid`.

- [x] **Шаг 8:** `WidgetBadge` — плашка по теме: `@Environment(\.colorScheme) private var scheme` и `.fill(scheme == .dark ? Color(tile: "#2c2d33") : .white)` с обводкой `Color(nsColor: .separatorColor)` 0.5 в светлой; `EntryIcon` `.other` — без изменений.

- [x] **Шаг 9:** `footer` — текст и «Вернуть Dock как было…» без изменений по смыслу; цвета `.secondary`, `.red`, `.orange` уже системные. «Удалить профиль» из прежней строки уходит в «−» (задача 5, шаг 2).

- [x] **Шаг 10:** `swift build`; коммит `git add Sources/topbar/AppWindowDockPage.swift && git commit -m "feat(window): Dock page — profiles as a draggable list, settings blocks, shelf as rows"`

### Задача 6: полка — свои виджеты, календарь, город

**Файлы:** `Sources/topbar/DockCommandEditor.swift`, `CalendarAccessRow.swift`, `WeatherCityPicker.swift`

- [x] **Шаг 1:** `CalendarAccessRow` и `WeatherCityPicker`: внешний `.padding(12).background(... Color.white.opacity(0.04))` → `SettingsBlock(padding: 12) { ... }`; поле города — ширина 220.
- [x] **Шаг 2:** `DockCommandEditor`:
  - подложка поля команды `Color.white.opacity(0.06)` → `Color(nsColor: .textBackgroundColor)` с обводкой `Color(nsColor: .separatorColor)` 0.5;
  - кольцо выбранного цвета `.white` → `Color.primary`;
  - выбранный срок: `Color.white.opacity(seconds == command.interval ? 0.2 : 0.06)` → `Color.primary.opacity(seconds == command.interval ? 0.16 : 0.06)`;
  - ответ: `Color.white.opacity(0.05)` → `SettingsBlock(padding: 10)`;
  - кнопки — в две строки: первая «Сохранить и проверить», «Поставить/Убрать из профиля», справа «Удалить…»/подтверждение; вторая — «раз в …»;
  - поле названия — `frame(maxWidth: 200)`.
- [x] **Шаг 3:** `swift build`; коммит `git add Sources/topbar/DockCommandEditor.swift Sources/topbar/CalendarAccessRow.swift Sources/topbar/WeatherCityPicker.swift && git commit -m "feat(window): custom widget editor, calendar and city in settings blocks, fit the narrow column"`

### Задача 7: остальные страницы и общие строки

**Файлы:** `Sources/topbar/AppWindowPages.swift`, `MenuBarListView.swift`, `MenuBarListController.swift`

- [x] **Шаг 1:** `MenuBarPage`: переключатель и кнопка — `SettingsBlock { SettingsRow(title: "Прятать значки по клику на знак topbar", isFirst: true) { Toggle(...).toggleStyle(.switch).labelsHidden() } }`, длинное пояснение — `SettingsFootnote`; блок доступа — `SettingsBlock(padding: 12)`; список значков — `ScrollView { SettingsBlock(padding: 4) { LazyVStack ... } }`. Отступы страницы `.padding(.horizontal, 20)`.
- [x] **Шаг 2:** `IslandPage`, `ClaudePage`, `GeneralPage` — остаются `Form(.grouped)`. В `ClaudePage` пояснение о лимитах переносится из строки в `footer:` секции: `Section { Toggle(...) } header: { Text("Лимиты Claude") } footer: { Text("Цифры Claude Code …").foregroundStyle(.secondary) }`.
- [x] **Шаг 3:** `MenuBarRow` — системные цвета вместо серых:
  - `Color(white: 0.18)` → `Color.primary.opacity(0.12)`, `Color(white: 0.2)` → `Color.primary.opacity(0.14)`;
  - подпись `Color(white: 0.62)` → `.secondary`;
  - глаз: `Color(white: hidden ? 0.85 : (hovering ? 0.8 : 0.5))` → `hidden ? Color.primary : (hovering ? Color.secondary : Color.secondary.opacity(0.6))`; стрелка «наверх» `Color(white: 0.7)` → `.secondary`;
  - булавка: `Color.white` → `Color.primary`, `Color(white: hovering ? 0.8 : 0.5)` → `hovering ? Color.secondary : Color.secondary.opacity(0.6)`;
  - наведение `Color(white: 0.14)` → `Color.primary.opacity(0.08)`.
- [x] **Шаг 4:** панель значков остаётся тёмной: в `MenuBarListController` `NSHostingView(rootView: MenuBarListView(model: model).environment(\.colorScheme, .dark))`.
- [x] **Шаг 5:** `swift build`; коммит `git add Sources/topbar/AppWindowPages.swift Sources/topbar/MenuBarListView.swift Sources/topbar/MenuBarListController.swift && git commit -m "feat(window): other pages in settings blocks; icon rows in system colours, the icons panel stays dark"`

### Задача 8: проверка

- [x] **Шаг 1:** `swift test` → все зелёные (390).
- [x] **Шаг 2:** пробная копия (`dev.topbar.docktrial`, `CFFIXED_USER_HOME`, свой сокет, `--debug-dock-preview`, `--debug-open-window <раздел> --debug-quiet`) — снимки всех пяти разделов и всех вкладок полки, в светлой и в тёмной теме (`defaults write -g AppleInterfaceStyle` у пробной копии через `CFFIXED_USER_HOME`, а не у владельца). Только в паузу владельца на обычном столе.
- [x] **Шаг 3:** сверить снимки с макетом «Б»: ничего не обрезано в правой части (~490 пт): кнопки своего виджета, строка групп, поле города.
- [ ] **Шаг 4:** настоящей мышью на пробной копии: перенос значка в ряду, перенос профиля в списке (номер ⌃⌥ поменялся), щелчок «убрать».
- [ ] **Шаг 5:** «Универсальный доступ»: нажатие строки раздела, строки профиля, вкладки полки и строки программы меняет выбор.
- [ ] **Шаг 6:** панель значков (правый клик по знаку topbar на пробной копии) — снимок: осталась тёмной.
- [x] **Шаг 7:** записать в этот план, что проверено и что нет; коммит `docs(window): checks`.

## Результат проверки (2026-12-22, после слияния main с 0.3.7)

- Снимки пробной копией: пять разделов и вкладки полки в тёмной и светлой теме; с тремя профилями, своим виджетом и группой.
  Светлая тема — временной вставкой `NSApp.appearance`: аргумент `-AppleInterfaceStyle Light` при тёмной системе не действует.
- Исправлено: ряд в три строки рисовался поверх пояснения; терминалы шли не по алфавиту.
- Не проверено: перетаскивание и щелчок настоящей мышью, нажатия через «Универсальный доступ», панель значков, блоки
  календаря и города (ниже видимой части списка). Шаги 4–6 ждут.
- Замечено: при трёх строках ряда полке остаётся мало высоты; похожие длинные названия профилей обрезаются одинаково.

- Перед 0.4.0 по ревью: ряд не выше трёх строк (дальше прокрутка), «Папки» прокручиваются, цель переноса профиля
  подсвечивается рамкой, у «Промежутка» плюс, клавиши названы словами, цвета панели значков ближе к прежним.
  Не исправлено: черта вставки загорается и там, где бросить нельзя; четыре кнопки своего виджета при подтверждении
  удаления могут не влезть. Владелец выпустил по снимкам, перетаскивание мышью не проверено.
