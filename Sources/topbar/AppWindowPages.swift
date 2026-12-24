import AppKit
import ServiceManagement
import SwiftUI
import TopbarCore

/// Значки строки меню: сворачивание, закрепить, убрать из списка, нажать.
struct MenuBarPage: View {
    @ObservedObject var window: AppWindowModel
    @ObservedObject var icons: MenuBarListModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsBlock {
                SettingsRow(title: "Прятать значки по клику на знак topbar", isFirst: true) {
                    if let title = icons.hidingTitle {
                        Button { window.perform { icons.toggleHiding() } } label: { Label(title, systemImage: icons.hidingSymbol) }
                    }
                    Toggle("Прятать значки по клику на знак topbar",
                           isOn: Binding(get: { Settings.hidesMenuBarIcons }, set: { _ in window.perform { window.menu.toggleHiding() } }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }
            SettingsFootnote("Прячется всё левее знака topbar. Значок, который должен остаться на виду, перетащите с зажатой ⌘ правее знака. Булавка ставит значок вверху списка и плиткой на острове, глаз убирает из списка, щелчок по строке нажимает сам значок.")
            if !icons.trusted {
                SettingsBlock(padding: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Чтобы увидеть значки других приложений, дайте topbar доступ «Универсальный доступ».")
                        HStack {
                            Button("Дать доступ") { icons.requestAccess() }
                            Button("Открыть настройки") { icons.openAccessSettings() }
                        }
                    }
                }
                Spacer()
            } else if icons.entries.isEmpty {
                ContentUnavailableView(icons.loading ? "Ищу значки…" : "Значков не найдено", systemImage: "menubar.rectangle")
            } else {
                ScrollView {
                    let sections = icons.sections
                    SettingsBlock(padding: 4) {
                        LazyVStack(spacing: 0) {
                            ForEach(sections.pinned + sections.recent + sections.hidden) { MenuBarRow(model: icons, entry: $0) }
                        }
                    }
                }
            }
            if let message = icons.message {
                Text(message).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }
}

/// Остров в вырезе.
struct IslandPage: View {
    @ObservedObject var window: AppWindowModel
    @ObservedObject var icons: MenuBarListModel

    var body: some View {
        Form {
            Section {
                toggle("Плеер: что играет и кнопки", Settings.playerEnabled) { window.menu.togglePlayer() }
                toggle("Звук, когда сессия Claude закончила", Settings.soundEnabled) { window.menu.toggleSound() }
                toggle("Закреплённые значки на острове", Settings.showsPinnedRow) { icons.setShowsPinnedRow(!Settings.showsPinnedRow) }
                // Значение из переключателя, а не «наоборот»: историю включают и с острова, и окно может показывать старое.
                Toggle("История буфера обмена на острове",
                       isOn: Binding(get: { Settings.keepsClipboard }, set: { on in window.perform { window.menu.onClipboardToggle?(on) } }))
            } footer: {
                Text("Остров показывает сессии Claude Code в вырезе экрана. Какие значки закреплены, выбирается булавкой в разделе «Значки сверху». История буфера — последние 20 текстов, только в памяти; помеченное менеджерами паролей не берётся.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private func toggle(_ title: String, _ value: Bool, _ action: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { _ in window.perform(action) }))
    }
}

/// Хуки и терминалы.
struct ClaudePage: View {
    @ObservedObject var window: AppWindowModel

    var body: some View {
        Form {
            Section("Хуки Claude Code") {
                LabeledContent("Состояние", value: window.menu.hooksStatus)
                HStack {
                    Button("Установить хуки…") { window.perform { window.menu.installHooks() } }
                    Button("Удалить хуки…") { window.perform { window.menu.removeHooks() } }
                }
            }
            Section {
                Toggle("Показывать на раскрытом острове расход за 5 часов и за неделю",
                       isOn: Binding(get: { window.menu.isUsageOn }, set: { on in window.perform { window.menu.setUsage(on) } }))
            } header: {
                Text("Лимиты Claude")
            } footer: {
                Text("Цифры Claude Code отдаёт своей строке статуса: topbar берёт копию, ваша строка статуса остаётся как была. Появляются после первого ответа в сессии в терминале; только у подписки.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Переход к вкладке терминала") {
                ForEach(TerminalScripting.drivers.sorted { $0.value.name.localizedCaseInsensitiveCompare($1.value.name) == .orderedAscending }, id: \.key) { id, driver in
                    LabeledContent(driver.name, value: AutomationAccess.shared.isGranted(id) ? "точная вкладка" : "по приложению")
                }
            }
            Section {
                Button("Настройка и подсказки…") { window.menu.showSetupGuide() }
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }
}

/// Автозапуск, обновления, сообщения автору, выход.
struct GeneralPage: View {
    @ObservedObject var window: AppWindowModel

    var body: some View {
        Form {
            Section {
                Toggle("Запускать при входе",
                       isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { _ in window.perform { window.menu.toggleLogin() } }))
            }
            if let updater = window.menu.updater {
                Section("Обновления") {
                    LabeledContent("Версия", value: updater.versionText)
                    if updater.isConfigured { Button("Проверить обновления…") { window.menu.checkForUpdates() } }
                }
            }
            if let telemetry = window.menu.telemetry, telemetry.isAvailable {
                Section("Автору") {
                    Toggle("Сообщать автору об использовании",
                           isOn: Binding(get: { telemetry.isEnabled }, set: { _ in window.perform { window.menu.toggleShare() } }))
                    HStack {
                        if telemetry.isEnabled {
                            Button("Изменить имя…") { window.menu.changeName() }
                            Button("Что отправляется…") { window.menu.showWhatIsSent() }
                        }
                        Button("Написать отзыв…") { window.menu.sendFeedback() }
                    }
                }
            }
            Section { Button("Выйти из topbar") { window.menu.quit() } }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
    }
}
