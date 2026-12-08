import AppKit
import SwiftUI
import TopbarCore

/// Погода для Dock от Open-Meteo. Запросы идут только когда виджет в ряду и город выбран; доступ к местоположению не нужен.
@MainActor
final class DockWeather: ObservableObject {
    private static let cityKey = "weatherCity"

    @Published private(set) var city: WeatherCity?
    @Published private(set) var report: WeatherReport?
    @Published private(set) var found: [WeatherCity] = []
    /// Что показать под полем поиска: «ничего не нашлось», «нет связи».
    @Published private(set) var searchNote: String?
    @Published private(set) var isFailing = false
    private var askedAt = Date.distantPast
    /// Пробный показ: свои данные, в сеть не ходим.
    private var isSample = false

    init() {
        city = UserDefaults.standard.data(forKey: Self.cityKey).flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) }
    }

    func useSample(_ city: WeatherCity, _ report: WeatherReport) {
        isSample = true
        self.city = city
        self.report = report
    }

    /// Пока Dock на экране: раз в полчаса, после неудачи — через пять минут.
    func refresh() {
        guard !isSample, let city, let url = city.forecastURL,
              Date().timeIntervalSince(askedAt) >= (isFailing || report == nil ? 300 : 1800) else { return }
        askedAt = Date()
        Task {
            let reply = await Self.load(url).flatMap(WeatherReport.init(data:))
            // Пока ждали ответ, город могли сменить.
            guard city == self.city else { return }
            isFailing = reply == nil
            if let reply { report = reply }
        }
    }

    func search(_ query: String) {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSample, !name.isEmpty, let url = WeatherCity.searchURL(name) else { return }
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
        askedAt = .distantPast
        if !isSample { UserDefaults.standard.set(try? JSONEncoder().encode(city), forKey: Self.cityKey) }
        refresh()
    }

    private static func load(_ url: URL) async -> Data? {
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// Погода в городе; щелчок раскрывает ближайшие часы и дни.
struct DockWeatherView: View {
    static let popoverId = "weather"
    @ObservedObject var model: DockModel
    @ObservedObject var weather: DockWeather
    let size: CGFloat

    var body: some View {
        face
            .dockTap(press)
            .accessibilityLabel(label)
            .popover(isPresented: Binding(get: { model.openPopoverId == Self.popoverId && weather.report != nil },
                                          set: { if !$0, model.openPopoverId == Self.popoverId { model.openPopoverId = nil } }), arrowEdge: .top) { details }
    }

    private func press() {
        guard weather.city != nil else { return model.showSettings(.dockRow) }
        weather.refresh()
        if weather.report != nil { model.openPopoverId = model.openPopoverId == Self.popoverId ? nil : Self.popoverId }
    }

    private var condition: WeatherCondition? { weather.report.map { WeatherCondition(code: $0.code, isDay: $0.isDay) } }

    private var face: some View {
        HStack(spacing: size * 0.12) {
            Image(systemName: condition?.symbol ?? "cloud.fill").symbolRenderingMode(.multicolor).font(.system(size: size * 0.38))
            VStack(alignment: .leading, spacing: 1) {
                // В маленьком ряду (предпросмотр в окне) вторая строка не читается: остаются значок и градусы.
                let isSmall = size < 32
                if !isSmall || weather.report != nil {
                    Text(weather.report.map { WeatherReport.degrees($0.temperature) } ?? "Погода")
                        .font(.system(size: max(isSmall ? 9 : 11, size * (weather.report == nil ? 0.22 : 0.32)), weight: .semibold)).monospacedDigit()
                }
                if !isSmall {
                    // «выбрать город» в две ширины значка не влезает: «Погода» над строкой уже есть.
                    Text(weather.city.map { weather.report == nil && weather.isFailing ? "нет связи" : $0.name } ?? "выбрать")
                        .font(.system(size: max(9, size * 0.19))).opacity(0.8).minimumScaleFactor(0.75)
                }
            }
            .lineLimit(1).foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 0.14)
        .frame(width: size * DockSizing.weatherUnits, height: size)
        .background {
            let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            if let condition { shape.fill(DockTheme.gradient(condition.color)) } else { shape.fill(DockTheme.plain) }
        }
    }

    @ViewBuilder private var details: some View {
        if let report = weather.report, let city = weather.city, let condition {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(city.name).font(.system(size: 13, weight: .semibold))
                        Text(WeatherReport.degrees(report.temperature)).font(.system(size: 34, weight: .medium)).monospacedDigit()
                        Text("\(condition.text) · ощущается \(WeatherReport.degrees(report.feelsLike))")
                        Text("Влажность \(report.humidity)%").opacity(0.8)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: condition.symbol).symbolRenderingMode(.multicolor).font(.system(size: 30))
                }
                Divider()
                HStack {
                    ForEach(report.hours(after: Date().timeIntervalSince1970, count: 4), id: \.time) { hour in
                        VStack(spacing: 4) {
                            Text(format(hour.time, "HH", report) + ":00").opacity(0.8)
                            Image(systemName: WeatherCondition(code: hour.code, isDay: hour.isDay).symbol).symbolRenderingMode(.multicolor).frame(height: 18)
                            Text(WeatherReport.degrees(hour.temperature)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Divider()
                ForEach(report.days.dropFirst(), id: \.time) { day in
                    HStack {
                        Text(format(day.time, "EE", report)).frame(width: 34, alignment: .leading)
                        Image(systemName: WeatherCondition(code: day.code, isDay: true).symbol).symbolRenderingMode(.multicolor).frame(width: 24)
                        Spacer()
                        Text(WeatherReport.degrees(day.low)).opacity(0.7).monospacedDigit().frame(width: 38, alignment: .trailing)
                        Text(WeatherReport.degrees(day.high)).monospacedDigit().frame(width: 38, alignment: .trailing)
                    }
                }
                Text(weather.isFailing ? "Нет связи: цифры прежние. Данные: Open-Meteo" : "Данные: Open-Meteo").font(.system(size: 10)).opacity(0.6)
            }
            .font(.system(size: 12)).foregroundStyle(.white)
            .frame(width: 230)
            .padding(14)
            .background(DockTheme.gradient(condition.color))
        }
    }

    private func format(_ time: Double, _ pattern: String, _ report: WeatherReport) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(secondsFromGMT: report.utcOffset)
        formatter.dateFormat = pattern
        return formatter.string(from: Date(timeIntervalSince1970: time))
    }

    private var label: String {
        guard let city = weather.city else { return "Погода: выбрать город" }
        guard let report = weather.report, let condition else { return "Погода, \(city.name): данных нет" }
        return "Погода, \(city.name): \(WeatherReport.degrees(report.temperature)), \(condition.text)"
    }
}

/// Выбор города на странице «Ряд и виджеты».
struct WeatherCityPicker: View {
    @ObservedObject var weather: DockWeather
    @State private var query = ""

    var body: some View {
        if let city = weather.city {
            LabeledContent("Город", value: [city.name, city.place].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        HStack {
            TextField("Название города", text: $query).textFieldStyle(.roundedBorder).labelsHidden().onSubmit { weather.search(query) }
            Button("Найти") { weather.search(query) }
        }
        ForEach(weather.found, id: \.self) { city in
            HStack {
                Text(city.name)
                Text(city.place).foregroundStyle(.secondary)
                Spacer()
                Button("Выбрать") { weather.choose(city) }.accessibilityLabel("Выбрать \(city.name), \(city.place)")
            }
        }
        if let note = weather.searchNote { Text(note).font(.caption).foregroundStyle(.secondary) }
        Text("Название города при поиске и его координаты (а с ними ваш IP-адрес) получает служба погоды Open-Meteo. Местоположение Mac не используется.")
            .font(.caption).foregroundStyle(.secondary)
    }
}
