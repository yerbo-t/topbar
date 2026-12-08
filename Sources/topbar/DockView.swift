import AppKit
import SwiftUI
import TopbarCore
import UniformTypeIdentifiers

/// Ряд своего Dock. Вся высота панели — подписи сверху и подложка снизу; прозрачное пропускает клики.
struct DockView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var metrics: DockMetrics
    static let labelHeight: CGFloat = 30
    static let margin: CGFloat = 6
    /// Прозрачные поля по бокам: без них подпись крайнего значка обрезалась краем панели.
    static let sideRoom: CGFloat = 80

    var body: some View {
        let style = model.style
        let size = metrics.iconSize
        HStack(alignment: .center, spacing: style.spacing) {
            if model.book.profiles.count > 1 { DockProfileTile(model: model, size: size) }
            ForEach(model.tiles) { tile in DockTileView(model: model, tile: tile, size: size) }
        }
        .padding(.horizontal, DockSizing.padding)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background {
            if style.isGlass {
                DockGlass(cornerRadius: style.cornerRadius)
            } else {
                let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
                let rgb = DockStyle.rgb(style.tint) ?? (0.11, 0.11, 0.12)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color(red: rgb.red, green: rgb.green, blue: rgb.blue).opacity(style.opacity))
                    shape.strokeBorder(.white.opacity(0.16), lineWidth: 1)
                }
            }
        }
        .contextMenu { DockCommonMenu(model: model) }
        .padding(.top, Self.labelHeight)
        .padding(.bottom, Self.margin)
        .padding(.horizontal, Self.sideRoom)
        .fixedSize()
        .environment(\.colorScheme, .dark)
    }
}

/// Размер значка, подобранный под экран, на котором Dock сейчас.
@MainActor
final class DockMetrics: ObservableObject {
    @Published var iconSize: CGFloat = 52
}

struct DockTileView: View {
    @ObservedObject var model: DockModel
    let tile: DockTile
    let size: CGFloat
    @State private var hovering = false
    @State private var dropping = false

    var body: some View {
        switch tile.kind {
        case .separator:
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: size * 0.8).frame(width: DockSizing.separatorWidth)
        case .item(.spacer):
            Color.white.opacity(0.001).frame(width: size * 0.5, height: size)
                .contextMenu { Button("Убрать разделитель") { model.remove(tile.id) } }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.music):
            DockMusicView(model: model, island: model.island, size: size)
                .contextMenu {
                    Toggle("Узкий вид", isOn: Binding(get: { model.style.isMusicNarrow }, set: { model.style.isMusicNarrow = $0 }))
                    Button("Убрать музыку из Dock") { model.remove(tile.id) }
                }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.date):
            DockDateView(size: size)
                .contextMenu { Button("Убрать дату из Dock") { model.remove(tile.id) } }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.timer):
            DockTimerView(model: model, size: size)
                .contextMenu { Button("Убрать таймер из Dock") { model.remove(tile.id) } }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.events):
            DockEventsView(model: model, events: model.events, size: size)
                .contextMenu { Button("Убрать события из Dock") { model.remove(tile.id) } }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.weather):
            DockWeatherView(model: model, weather: model.weather, size: size)
                .contextMenu {
                    Button("Выбрать город…") { model.showSettings(.dockRow) }
                    Button("Убрать погоду из Dock") { model.remove(tile.id) }
                }
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.app(let app)):
            iconButton(app.name, image: model.icon(path: app.path), badge: model.badges[app.path]) { model.open(app) }
                .contextMenu { appMenu(app, pinned: true) }
                .modifier(Reorder(model: model, id: tile.id) { model.open(files: $0, with: app) })
        case .running(let app):
            iconButton(app.name, image: model.icon(path: app.path), badge: model.badges[app.path]) { model.open(app) }
                .contextMenu { appMenu(app, pinned: false) }
                .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                    Reorder.load(providers) { model.open(files: $0, with: app) }
                    return true
                }
        case .item(.group(let group)):
            DockGroupView(model: model, group: group, size: size, isRunning: tile.isRunning)
                .modifier(Reorder(model: model, id: tile.id, files: nil))
        case .item(.folder(let path)):
            iconButton(FileManager.default.displayName(atPath: path), image: model.icon(path: path), badge: nil) { model.open(path: path) }
                .contextMenu {
                    Button("Показать в Finder") { model.reveal(path: path) }
                    Button("Убрать из Dock") { model.remove(tile.id) }
                }
        case .trash:
            iconButton("Корзина", image: NSImage(named: model.isTrashFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage(), badge: nil) { model.openTrash() }
                .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                    Reorder.load(providers) { model.trash($0) }
                    return true
                }
        }
    }

    private func iconButton(_ name: String, image: NSImage, badge: String?, action: @escaping () -> Void) -> some View {
        Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        .dockTap(action)
        .overlay(alignment: .topTrailing) {
            if let badge {
                Text(badge).font(.system(size: max(10, size * 0.2), weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 5).frame(minWidth: size * 0.34, minHeight: size * 0.34)
                    .background(Capsule().fill(.red)).offset(x: 4, y: -3).allowsHitTesting(false)
            }
        }
        .dockDecoration(name: name, isRunning: tile.isRunning, hovering: $hovering)
        .accessibilityLabel(name)
    }

    @ViewBuilder private func appMenu(_ app: DockApp, pinned: Bool) -> some View {
        if pinned {
            Button("Открепить") { model.remove(tile.id) }
        } else {
            Button("Закрепить в Dock") { model.pin(app) }
        }
        Menu("В группу") {
            ForEach(model.groups, id: \.id) { group in Button(group.name) { model.group(app, into: group.id) } }
            Button("Новая группа") { model.group(app, into: nil) }
        }
        Button("Показать в Finder") { model.reveal(path: app.path) }
        if tile.isRunning {
            Divider()
            Button("Скрыть") { model.hide(app) }
            if app.bundleId != DockApp.finder.bundleId { Button("Завершить") { model.quit(app) } }
        }
        Divider()
        DockCommonMenu(model: model)
    }
}

/// Общие пункты любого меню Dock: профиль, настройка, вернуть системный.
struct DockCommonMenu: View {
    @ObservedObject var model: DockModel

    var body: some View {
        Menu("Профиль") { DockProfileItems(model: model) }
        Button("Настроить Dock…") { model.onShowSettings?() }
        Button("Вернуть системный Dock") { model.onUseSystemDock?() }
    }
}

struct DockProfileItems: View {
    @ObservedObject var model: DockModel

    var body: some View {
        ForEach(model.book.profiles) { profile in
            Toggle(profile.name, isOn: Binding(get: { model.book.activeId == profile.id }, set: { _ in model.selectProfile(profile.id) }))
        }
        Divider()
        Button("Новый профиль из этого") { model.addProfile(); model.onShowSettings?() }
    }
}

/// Ячейка текущего профиля в начале ряда (когда профилей несколько): щелчок открывает выбор.
struct DockProfileTile: View {
    @ObservedObject var model: DockModel
    let size: CGFloat
    @State private var hovering = false

    var body: some View {
        Menu {
            DockProfileItems(model: model)
        } label: {
            Text(String(model.book.active.name.prefix(2)))
                .font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(.white.opacity(0.14)))
        .dockDecoration(name: "Профиль: \(model.book.active.name)", isRunning: false, hovering: $hovering)
        .accessibilityLabel("Профиль Dock: \(model.book.active.name)")
    }
}

struct DockButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.25 : 0).contentShape(Rectangle())
    }
}

/// Щелчок по ячейке с коротким затемнением в ответ. Отклик после щелчка, а не на нажатие: жест, следящий за нажатой
/// кнопкой мыши, отнял бы перенос ячейки.
private struct DockTap: ViewModifier {
    let action: () -> Void
    @State private var isFlashing = false

    func body(content: Content) -> some View {
        content
            .brightness(isFlashing ? -0.25 : 0)
            .contentShape(Rectangle())
            .onTapGesture {
                isFlashing = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { isFlashing = false }
                action()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

extension View {
    /// Щелчок по ячейке ряда. Не `Button`: в панели Dock перенос с кнопки не начинается (проверено на macOS 27.2),
    /// с обычного вида — начинается.
    func dockTap(_ action: @escaping () -> Void) -> some View {
        modifier(DockTap(action: action))
    }

    /// Подпись над значком под курсором и точка у запущенного — не занимают места в ряду.
    func dockDecoration(name: String, isRunning: Bool, hovering: Binding<Bool>) -> some View {
        onHover { hovering.wrappedValue = $0 }
            .overlay(alignment: .top) {
                if hovering.wrappedValue {
                    Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Color(white: 0.1).opacity(0.95)))
                        .fixedSize().offset(y: -36).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if isRunning { Circle().fill(.white.opacity(0.85)).frame(width: 4, height: 4).offset(y: 5).allowsHitTesting(false) }
            }
            .zIndex(hovering.wrappedValue ? 1 : 0)
    }
}

/// Перетаскивание: плитки меняются местами, файлы отдаются приложению.
struct Reorder: ViewModifier {
    let model: DockModel
    let id: String
    let files: (([URL]) -> Void)?
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrag {
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .ownProcess) { done in
                    done(Data(DockDrag.payload(id).utf8), nil)
                    return nil
                }
                return provider
            }
            .onDrop(of: files == nil ? [.utf8PlainText] : [.utf8PlainText, .fileURL], isTargeted: $targeted) { providers in
                // Сначала файлы: перенос из Finder несёт и ссылку, и текст.
                if providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
                    guard let files else { return false }
                    Self.load(providers, then: files)
                } else if let tile = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier) }) {
                    _ = tile.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, _ in
                        guard let data, let source = DockDrag.tileId(from: String(decoding: data, as: UTF8.self)) else { return }
                        Task { @MainActor in model.move(source, onto: id) }
                    }
                }
                return true
            }
            .opacity(targeted ? 0.6 : 1)
    }

    static func load(_ providers: [NSItemProvider], then action: @escaping @MainActor ([URL]) -> Void) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                Task { @MainActor in action([url]) }
            }
        }
    }
}

/// Группа: четыре мини-значка, щелчок раскрывает список.
struct DockGroupView: View {
    @ObservedObject var model: DockModel
    let group: DockGroup
    let size: CGFloat
    let isRunning: Bool
    @State private var hovering = false

    var body: some View {
        let toggle = { model.openPopoverId = model.openPopoverId == group.id ? nil : group.id }
        return Group {
            let mini = size * 0.38
            VStack(spacing: size * 0.04) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: size * 0.04) {
                        ForEach(0..<2, id: \.self) { column in
                            let index = row * 2 + column
                            if index < group.apps.count {
                                Image(nsImage: model.icon(path: group.apps[index].path)).resizable().frame(width: mini, height: mini)
                            } else {
                                Color.clear.frame(width: mini, height: mini)
                            }
                        }
                    }
                }
            }
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(.white.opacity(0.14)))
        }
        .dockTap(toggle)
        .dockDecoration(name: group.name, isRunning: isRunning, hovering: $hovering)
        .accessibilityLabel("Группа «\(group.name)»")
        .popover(isPresented: Binding(get: { model.openPopoverId == group.id }, set: { if !$0, model.openPopoverId == group.id { model.openPopoverId = nil } }), arrowEdge: .top) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 6), count: min(max(group.apps.count + 1, 2), 4)), spacing: 10) {
                ForEach(group.apps, id: \.bundleId) { app in
                    Button { model.open(app) } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: model.icon(path: app.path)).resizable().frame(width: 48, height: 48)
                            Text(app.name).font(.system(size: 11)).lineLimit(1)
                        }
                        .frame(width: 84)
                    }
                    .buttonStyle(DockButtonStyle())
                    .contextMenu { Button("Убрать из группы") { model.removeFromGroup(app) } }
                }
                Button { model.editGroup(group.id) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4])))
                        Text("Добавить").font(.system(size: 11))
                    }
                    .frame(width: 84)
                }
                .buttonStyle(DockButtonStyle())
                .accessibilityLabel("Добавить приложение в группу")
            }
            .padding(14)
        }
        .contextMenu {
            Button("Расформировать") { model.ungroup(group.id) }
            Divider()
            DockCommonMenu(model: model)
        }
    }
}
