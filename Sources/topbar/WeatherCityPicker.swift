import SwiftUI
import TopbarCore

/// Город для виджета «Погода»: вписывается руками, местоположение не спрашивается.
struct WeatherCityPicker: View {
    @ObservedObject var weather: DockWeather
    @State private var query = ""

    var body: some View {
        SettingsBlock(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(weather.city.map { "Погода: \($0.name)" } ?? "Погода: город не выбран").font(.system(size: 13, weight: .medium))
                    if let report = weather.report { Text(WeatherReport.degrees(report.temperature)).foregroundStyle(.secondary) }
                    Spacer()
                }
                HStack(spacing: 8) {
                    TextField("Город, например Алматы", text: $query).textFieldStyle(.roundedBorder).frame(width: 220)
                        .onSubmit { weather.search(query) }
                    Button("Найти") { weather.search(query) }.disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let note = weather.searchNote { Text(note).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                ForEach(weather.found, id: \.self) { city in
                    Button { weather.choose(city); query = "" } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "mappin").foregroundStyle(.secondary)
                            Text(city.name)
                            Text(city.place).foregroundStyle(.secondary)
                        }
                        .font(.system(size: 12)).padding(.vertical, 3).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text("Прогноз даёт Open-Meteo. Уходит только название при поиске и координаты города, округлённые до километра.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
