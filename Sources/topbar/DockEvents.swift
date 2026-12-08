import AppKit
import EventKit
import SwiftUI
import TopbarCore

/// События календаря для Dock. Доступ спрашивается только по действию владельца: переключатель виджета или щелчок по плитке.
@MainActor
final class DockEvents: ObservableObject {
    enum Access { case notAsked, granted, denied }

    @Published private(set) var events: [AgendaEvent] = []
    @Published private(set) var access = Access.notAsked
    private let store = EKEventStore()
    private var loadedAt = Date.distantPast
    /// Пробный показ: свои события, настоящий календарь не трогаем.
    private var isSample = false

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func useSample(_ events: [AgendaEvent]) {
        isSample = true
        access = .granted
        self.events = events
    }

    /// Пока Dock на экране: не чаще раза в минуту, изменения календаря приходят отдельно.
    func refresh() {
        if Date().timeIntervalSince(loadedAt) >= 60 { reload() }
    }

    func reload() {
        guard !isSample else { return }
        loadedAt = Date()
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notAsked
        default: access = .denied
        }
        guard access == .granted else { return events = [] }
        let now = Date()
        let week = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 86400), calendars: nil)
        let found = store.events(matching: week).map { event in
            AgendaEvent(id: "\(event.eventIdentifier ?? event.title ?? "")@\(event.startDate.timeIntervalSince1970)",
                        title: event.title ?? "Без названия", start: event.startDate, end: event.endDate,
                        isAllDay: event.isAllDay, color: Self.hex(event.calendar?.color))
        }
        if found != events { events = found }
    }

    /// Системное окно с вопросом — один раз; после отказа остаётся только дорога в настройки.
    func requestAccess() {
        guard !isSample else { return }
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

/// Ближайшее событие; щелчок раскрывает неделю по дням.
struct DockEventsView: View {
    static let popoverId = "events"
    @ObservedObject var model: DockModel
    @ObservedObject var events: DockEvents
    let size: CGFloat
    private static let locale = Locale(identifier: "ru_RU")

    var body: some View {
        TimelineView(.everyMinute) { context in
            face(now: context.date)
                .dockTap(press)
                .accessibilityLabel(label(now: context.date))
        }
        .popover(isPresented: Binding(get: { model.openPopoverId == Self.popoverId },
                                      set: { if !$0, model.openPopoverId == Self.popoverId { model.openPopoverId = nil } }), arrowEdge: .top) { week }
    }

    private func press() {
        if events.access != .granted { return events.requestAccess() }
        events.reload()
        model.openPopoverId = model.openPopoverId == Self.popoverId ? nil : Self.popoverId
    }

    private func face(now: Date) -> some View {
        let next = events.access == .granted ? DockAgenda.next(events.events, now: now, calendar: .current) : nil
        let backing = next?.color.flatMap(TileColor.init(hex:))?.darkened()
        return HStack(spacing: size * 0.12) {
            RoundedRectangle(cornerRadius: 2).fill(backing == nil ? color(next?.color) : .white).frame(width: 3, height: size * 0.56)
            VStack(alignment: .leading, spacing: 2) {
                Text(next?.title ?? (events.access == .granted ? "Нет событий" : "Календарь"))
                    .font(.system(size: max(10, size * 0.22), weight: .semibold))
                Text(next.map { DockAgenda.when($0, now: now, calendar: .current, locale: Self.locale) }
                     ?? (events.access == .granted ? "на неделю" : "дать доступ"))
                    .font(.system(size: max(9, size * 0.19))).opacity(0.8)
            }
            .lineLimit(1).foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 0.16)
        .frame(width: size * DockSizing.eventsUnits, height: size)
        .background {
            let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            if let backing { shape.fill(DockTheme.gradient(backing)) } else { shape.fill(DockTheme.plain) }
        }
    }

    private var week: some View {
        let now = Date()
        let days = DockAgenda.days(events.events, now: now, calendar: .current, locale: Self.locale)
        return VStack(alignment: .leading, spacing: 10) {
            if days.isEmpty {
                Text("На этой неделе событий нет").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(days) { day in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(day.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                                ForEach(day.events) { row($0, now: now) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(CGFloat(days.reduce(0) { $0 + $1.events.count }) * 40 + CGFloat(days.count) * 24, 320))
            }
            Button("Открыть Календарь") {
                model.openPopoverId = nil
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calendar.app"), configuration: NSWorkspace.OpenConfiguration())
            }
            .buttonStyle(DockChipStyle(fill: days.first?.events.first?.color.flatMap(TileColor.init(hex:)).map { DockTheme.color($0.darkened()) } ?? DockTheme.plain, isWide: true))
        }
        .frame(width: 260)
        .padding(14)
    }

    private func row(_ event: AgendaEvent, now: Date) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color(event.color)).frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(DockAgenda.when(event, now: now, calendar: .current, locale: Self.locale))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func color(_ hex: String?) -> Color {
        guard let rgb = hex.flatMap(DockStyle.rgb) else { return .gray }
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private func label(now: Date) -> String {
        guard events.access == .granted else { return "Календарь: дать доступ" }
        guard let next = DockAgenda.next(events.events, now: now, calendar: .current) else { return "Календарь: событий нет" }
        return "Событие «\(next.title)», \(DockAgenda.when(next, now: now, calendar: .current, locale: Self.locale))"
    }
}
