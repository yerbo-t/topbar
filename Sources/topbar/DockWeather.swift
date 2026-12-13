import Foundation
import TopbarCore

/// Погода для виджета от Open-Meteo. Запросы идут, только пока виджет в ряду и город выбран; местоположение не нужно.
@MainActor
final class DockWeather: ObservableObject {
    private static let cityKey = "weatherCity"

    @Published private(set) var city: WeatherCity?
    @Published private(set) var report: WeatherReport?
    @Published private(set) var found: [WeatherCity] = []
    /// Что показать под полем поиска: «ищу», «ничего не нашлось», «нет связи».
    @Published private(set) var searchNote: String?
    @Published private(set) var isFailing = false
    var onChange: () -> Void = {}
    private var askedAt = Date.distantPast
    /// Пробный показ: город не сохраняется.
    private let isPreview: Bool

    init(isPreview: Bool) {
        self.isPreview = isPreview
        city = isPreview ? nil : UserDefaults.standard.data(forKey: Self.cityKey).flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) }
    }

    /// Раз в полчаса, после неудачи — через пять минут.
    func refresh() {
        guard let city, let url = city.forecastURL,
              Date().timeIntervalSince(askedAt) >= (isFailing || report == nil ? 300 : 1800) else { return }
        askedAt = Date()
        Task {
            let reply = await Self.load(url).flatMap(WeatherReport.init(data:))
            // Пока ждали ответ, город могли сменить.
            guard city == self.city else { return }
            isFailing = reply == nil
            if let reply { report = reply }
            onChange()
        }
    }

    func search(_ query: String) {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let url = WeatherCity.searchURL(name) else { return }
        searchNote = "Ищу…"
        Task {
            guard let data = await Self.load(url) else { return searchNote = "Нет связи со службой погоды." }
            found = WeatherCity.found(in: data)
            searchNote = found.isEmpty ? "Такого города не нашлось." : nil
        }
    }

    func choose(_ city: WeatherCity) {
        self.city = city
        found = []
        report = nil
        isFailing = false
        askedAt = .distantPast
        if !isPreview { UserDefaults.standard.set(try? JSONEncoder().encode(city), forKey: Self.cityKey) }
        onChange()
        refresh()
    }

    private static func load(_ url: URL) async -> Data? {
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
