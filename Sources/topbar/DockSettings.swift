import AppKit
import SwiftUI
import TopbarCore
import UniformTypeIdentifiers

/// Окно «Настроить Dock». Пока открыто, свой Dock виден — изменения видно сразу на нём.
@MainActor
final class DockSettingsController: NSObject, NSWindowDelegate {
    private let model: DockModel
    private weak var controller: DockController?
    private var window: NSWindow?

    init(model: DockModel, controller: DockController) {
        self.model = model
        self.controller = controller
    }

    var isShown: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            win.title = "Свой Dock"
            win.isReleasedWhenClosed = false
            win.appearance = NSAppearance(named: .darkAqua)
            win.contentView = NSHostingView(rootView: DockSettingsView(model: model))
            win.delegate = self
            win.center()
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.controller?.update() }
    }
}

struct DockSettingsView: View {
    @ObservedObject var model: DockModel

    var body: some View {
        Form {
            Section("Профиль") {
                Picker("Профиль", selection: Binding(get: { model.book.activeId }, set: { model.selectProfile($0) })) {
                    ForEach(model.book.profiles) { Text($0.name).tag($0.id) }
                }
                TextField("Название", text: Binding(get: { model.book.active.name }, set: { model.renameProfile(model.book.activeId, to: $0) }))
                HStack {
                    Button("Новый из этого") { model.addProfile() }
                    Button("Удалить профиль", role: .destructive) { confirmRemoval() }.disabled(model.book.profiles.count < 2)
                }
            }
            Section("Вид") {
                slider("Размер значков", \.iconSize, DockStyle.iconSizes)
                slider("Промежуток", \.spacing, DockStyle.spacings)
                slider("Скругление", \.cornerRadius, DockStyle.cornerRadii)
                slider("Плотность подложки", \.opacity, DockStyle.opacities)
                ColorPicker("Цвет подложки", selection: tint, supportsOpacity: false)
                Toggle("Виден всегда (лежит поверх окон)", isOn: $model.style.isAlwaysVisible)
            }
            Section("В ряду") {
                ForEach(model.items) { item in row(item) }
            }
            Section {
                HStack {
                    Button("Приложение…") { pickApp() }
                    Button("Папка…") { pickFolder() }
                    Button("Разделитель") { model.addSpacer() }
                    Button("Музыка") { model.addMusic() }.disabled(model.items.contains(.music))
                }
                Button("Перенести заново из системного Dock") { model.importFromSystemDock(SystemDock.preferences()) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 560)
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

    private func row(_ item: DockItem) -> some View {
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
            case .group(let group):
                Image(systemName: "square.grid.2x2")
                TextField("Название группы", text: Binding(get: { group.name }, set: { model.rename(group.id, to: $0) })).labelsHidden()
                Text("\(group.apps.count)").foregroundStyle(.secondary)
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

    private func confirmRemoval() {
        let profile = model.book.active
        let alert = NSAlert()
        alert.messageText = "Удалить профиль «\(profile.name)»?"
        alert.informativeText = "Его ряд и вид пропадут. Приложения на Mac останутся на месте."
        alert.addButton(withTitle: "Удалить")
        alert.addButton(withTitle: "Отмена")
        if alert.runModal() == .alertFirstButtonReturn { model.removeProfile(profile.id) }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { for url in panel.urls { model.addApp(at: url) } }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { model.addFolder(path: url.path) }
    }
}
