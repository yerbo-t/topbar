import SwiftUI
import TopbarCore

/// Виджету «Событие» нужен доступ к календарю. Спрашиваем только по кнопке.
struct CalendarAccessRow: View {
    @ObservedObject var calendar: DockCalendar

    var body: some View {
        if calendar.access != .granted {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(.orange)
                Text(calendar.access == .denied ? "Доступ к календарю закрыт — событие не видно." : "Событию нужен доступ к календарю.")
                Spacer()
                Button(calendar.access == .denied ? "Открыть настройки" : "Дать доступ") { calendar.requestAccess() }
            }
            .font(.system(size: 12))
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
        }
    }
}
