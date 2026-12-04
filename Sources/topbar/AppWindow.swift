import AppKit
import SwiftUI

/// Разделы окна программы.
enum AppSection: String, CaseIterable, Identifiable {
    case tiles, dockApps, dockGroups, dockRow, dockStyle, menuBar, island, claude, general
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiles: "Значки в системном Dock"
        case .dockApps: "Приложения"
        case .dockGroups: "Группы"
        case .dockRow: "Ряд и виджеты"
        case .dockStyle: "Внешний вид"
        case .menuBar: "Значки сверху"
        case .island: "Остров (вырез)"
        case .claude: "Claude Code"
        case .general: "Основные"
        }
    }

    var symbol: String {
        switch self {
        case .tiles: "dock.rectangle"
        case .dockApps: "square.grid.3x3.fill"
        case .dockGroups: "folder.fill"
        case .dockRow: "rectangle.split.3x1.fill"
        case .dockStyle: "paintbrush.fill"
        case .menuBar: "menubar.rectangle"
        case .island: "rectangle.topthird.inset.filled"
        case .claude: "terminal.fill"
        case .general: "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .tiles: .mint
        case .dockApps: .blue
        case .dockGroups: .indigo
        case .dockRow: .purple
        case .dockStyle: .pink
        case .menuBar: .teal
        case .island: .orange
        case .claude: .green
        case .general: .gray
        }
    }

    var isDock: Bool { [.dockApps, .dockGroups, .dockRow, .dockStyle].contains(self) }
}

/// Что показывает окно: выбранный раздел и перерисовка после действий, состояние которых лежит вне SwiftUI.
@MainActor
final class AppWindowModel: ObservableObject {
    @Published var section: AppSection = .dockApps
    unowned let menu: MenuController
    let dock: DockController

    init(menu: MenuController, dock: DockController) {
        self.menu = menu
        self.dock = dock
    }

    var icons: MenuBarListModel { menu.iconModel }

    func changed() { objectWillChange.send() }

    /// Действие меню и сразу свежее состояние в окне.
    func perform(_ action: () -> Void) {
        action()
        changed()
    }
}

/// Настоящее окно программы. Приложение и при нём остаётся без значка в Dock и ⌘Tab — см. `show`.
@MainActor
final class AppWindowController: NSObject, NSWindowDelegate {
    let model: AppWindowModel
    private var window: NSWindow?
    private var observer: NSObjectProtocol?

    init(menu: MenuController, dock: DockController) {
        model = AppWindowModel(menu: menu, dock: dock)
    }

    var isShown: Bool { window?.isVisible == true }

    func show(_ section: AppSection? = nil) {
        if let section { model.section = section }
        if window == nil {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: AppWindowView.width, height: AppWindowView.height),
                               styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            win.title = "topbar"
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isMovableByWindowBackground = true
            win.isReleasedWhenClosed = false
            win.identifier = Dialog.hostId
            win.appearance = NSAppearance(named: .darkAqua)
            win.contentView = NSHostingView(rootView: AppWindowView(model: model))
            win.delegate = self
            win.center()
            window = win
        }
        model.dock.prepareForSettings()
        model.icons.recheckAccess()
        model.icons.refresh()
        // Для снимков при проверке: окно за чужими, фокус у владельца не отбирается.
        if CommandLine.arguments.contains("--debug-quiet") { window?.orderBack(nil); return }
        // Обычной программой (значок в Dock и ⌘Tab) на время окна не становимся: тогда на macOS 27 меню Dock при
        // полноэкранном столе открывалось на другом столе, и его не было видно.
        if NSApp.mainMenu == nil { NSApp.mainMenu = Self.mainMenu() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // Вернулись из системных настроек (доступ, автозапуск) — перечитываем.
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isShown else { return }
                    self.model.icons.recheckAccess()
                    self.model.icons.refresh()
                    self.model.changed()
                }
            }
        }
    }

    /// Ответ на лист меняет то, что окно показывает: перечитываем после того, как ответ обработан.
    func windowDidEndSheet(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.model.changed() }
    }

    /// Самого меню не видно, но без него не работают ⌘C/⌘V в полях и ⌘W.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(NSMenuItem(title: name, action: action, keyEquivalent: key)) }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        submenu("topbar", [("Скрыть topbar", #selector(NSApplication.hide(_:)), "h"), ("Выйти из topbar", #selector(NSApplication.terminate(_:)), "q")])
        submenu("Правка", [("Отменить", Selector(("undo:")), "z"), ("Вырезать", #selector(NSText.cut(_:)), "x"),
                           ("Скопировать", #selector(NSText.copy(_:)), "c"), ("Вставить", #selector(NSText.paste(_:)), "v"),
                           ("Выбрать всё", #selector(NSText.selectAll(_:)), "a")])
        submenu("Окно", [("Свернуть", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Закрыть", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}

struct AppWindowView: View {
    @ObservedObject var model: AppWindowModel
    static let width: CGFloat = 940
    static let height: CGFloat = 660
    static let sidebarWidth: CGFloat = 220

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(model.section.title).font(.system(size: 20, weight: .bold))
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
                page.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.width, height: Self.height)
        .preferredColorScheme(.dark)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("topbar").font(.system(size: 20, weight: .bold)).padding(.horizontal, 12).padding(.bottom, 10)
            heading("Dock")
            row(.tiles)
            ForEach(AppSection.allCases.filter(\.isDock)) { row($0) }
            heading("Верх экрана")
            row(.menuBar)
            row(.island)
            heading("Программа")
            row(.claude)
            row(.general)
            Spacer()
        }
        .padding(.horizontal, 10).padding(.top, 38)
        .frame(width: Self.sidebarWidth)
        .background(Color.white.opacity(0.035))
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
    }

    private func row(_ section: AppSection) -> some View {
        Button { model.section = section } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(RoundedRectangle(cornerRadius: 6).fill(section.color.gradient))
                Text(section.title).font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(model.section == section ? Color.white.opacity(0.12) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.section == section ? .isSelected : [])
    }

    @ViewBuilder private var page: some View {
        switch model.section {
        case .tiles: TilesPage(window: model, tiles: model.dock.tiles, model: model.dock.model)
        case .dockApps, .dockGroups, .dockRow, .dockStyle:
            DockPages(window: model, controller: model.dock, model: model.dock.model, section: model.section)
        case .menuBar: MenuBarPage(window: model, icons: model.icons)
        case .island: IslandPage(window: model, icons: model.icons)
        case .claude: ClaudePage(window: model)
        case .general: GeneralPage(window: model)
        }
    }
}
