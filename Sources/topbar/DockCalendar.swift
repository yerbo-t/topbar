import AppKit
import EventKit
import TopbarCore

/// Календарь для виджета «Событие». Доступ спрашивается только по действию владельца: щелчок по значку или кнопка на странице Dock.
@MainActor
final class DockCalendar: ObservableObject {
    @Published private(set) var events: [AgendaEvent] = []
    @Published private(set) var access = TileState.Agenda.Access.notAsked
    var onChange: () -> Void = {}
    private let store = EKEventStore()
    private var loadedAt = Date.distantPast

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        access = Self.currentAccess
    }

    private static var currentAccess: TileState.Agenda.Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Пока виджет в ряду: не чаще раза в минуту, изменения календаря приходят отдельно.
    func refresh() {
        if Date().timeIntervalSince(loadedAt) >= 60 { reload() }
    }

    func reload() {
        loadedAt = Date()
        access = Self.currentAccess
        var found: [AgendaEvent] = []
        if access == .granted {
            let now = Date()
            let week = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 86400), calendars: nil)
            found = store.events(matching: week).map { event in
                AgendaEvent(id: "\(event.eventIdentifier ?? event.title ?? "")@\(event.startDate.timeIntervalSince1970)",
                            title: event.title ?? "Без названия", start: event.startDate, end: event.endDate,
                            isAllDay: event.isAllDay, color: Self.hex(event.calendar?.color))
            }
        }
        if found != events { events = found }
        onChange()
    }

    /// Системное окно с вопросом — один раз; после отказа остаётся только дорога в настройки.
    func requestAccess() {
        reload()
        switch access {
        case .granted: return
        case .denied:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
        case .notAsked:
            NSApp.activate(ignoringOtherApps: true)
            store.requestFullAccessToEvents { [weak self] _, _ in
                Task { @MainActor in
                    // Хранилище, созданное до разрешения, календарей не видит.
                    self?.store.reset()
                    self?.reload()
                }
            }
        }
    }

    private static func hex(_ color: NSColor?) -> String? {
        guard let rgb = color?.usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
    }
}
