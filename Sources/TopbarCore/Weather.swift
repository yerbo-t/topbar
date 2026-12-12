import Foundation

/// Город погоды, выбранный владельцем. Службе уходит только название при поиске и округлённые координаты потом.
public struct WeatherCity: Codable, Hashable, Sendable {
    public var name: String
    /// Область и страна — чтобы различить одноимённые.
    public var place: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, place: String, latitude: Double, longitude: Double) {
        self.name = name
        self.place = place
        self.latitude = latitude
        self.longitude = longitude
    }

    public static func searchURL(_ query: String) -> URL? {
        url("geocoding-api.open-meteo.com", "/v1/search", [("name", query), ("count", "5"), ("language", "ru"), ("format", "json")])
    }

    public var forecastURL: URL? {
        // Два знака — около километра: точнее погоде не нужно.
        Self.url("api.open-meteo.com", "/v1/forecast", [
            ("latitude", String(format: "%.2f", latitude)), ("longitude", String(format: "%.2f", longitude)),
            ("current", "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day"),
            ("hourly", "temperature_2m,weather_code,is_day"), ("daily", "weather_code,temperature_2m_max,temperature_2m_min"),
            ("timezone", "auto"), ("timeformat", "unixtime"), ("forecast_days", "5"),
        ])
    }

    public static func found(in data: Data) -> [WeatherCity] {
        struct Reply: Decodable {
            struct City: Decodable { let name: String; let latitude, longitude: Double; let admin1, country: String? }
            let results: [City]?
        }
        let cities = (try? JSONDecoder().decode(Reply.self, from: data))?.results ?? []
        return cities.map { city in
            let place = [city.admin1 == city.name ? nil : city.admin1, city.country].compactMap { $0 }.joined(separator: ", ")
            return WeatherCity(name: city.name, place: place, latitude: city.latitude, longitude: city.longitude)
        }
    }

    private static func url(_ host: String, _ path: String, _ query: [(String, String)]) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.percentEncodedQuery = query.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
        return parts.url
    }
}

/// Ответ службы погоды в том объёме, который показывает Dock.
public struct WeatherReport: Codable, Equatable, Sendable {
    public struct Hour: Codable, Equatable, Sendable { public var time: Double; public var temperature: Double; public var code: Int; public var isDay: Bool }
    public struct Day: Codable, Equatable, Sendable { public var time: Double; public var code: Int; public var high: Double; public var low: Double }

    public var temperature: Double
    public var feelsLike: Double
    public var humidity: Int
    public var code: Int
    public var isDay: Bool
    /// Смещение города от UTC, секунды: часы и дни показываются по времени города.
    public var utcOffset: Int
    public var hourly: [Hour]
    public var days: [Day]

    public init?(data: Data) {
        struct Reply: Decodable {
            struct Current: Decodable { let temperature_2m, apparent_temperature, relative_humidity_2m: Double; let weather_code, is_day: Int }
            struct Hourly: Decodable { let time, temperature_2m: [Double]; let weather_code, is_day: [Int] }
            struct Daily: Decodable { let time, temperature_2m_max, temperature_2m_min: [Double]; let weather_code: [Int] }
            let utc_offset_seconds: Int
            let current: Current
            let hourly: Hourly
            let daily: Daily
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        temperature = reply.current.temperature_2m
        feelsLike = reply.current.apparent_temperature
        humidity = Int(reply.current.relative_humidity_2m)
        code = reply.current.weather_code
        isDay = reply.current.is_day != 0
        utcOffset = reply.utc_offset_seconds
        let hours = reply.hourly
        hourly = zip(hours.time, zip(hours.temperature_2m, zip(hours.weather_code, hours.is_day)))
            .map { Hour(time: $0, temperature: $1.0, code: $1.1.0, isDay: $1.1.1 != 0) }
        let daily = reply.daily
        days = zip(daily.time, zip(daily.weather_code, zip(daily.temperature_2m_max, daily.temperature_2m_min)))
            .map { Day(time: $0, code: $1.0, high: $1.1.0, low: $1.1.1) }
    }

    public func hours(after now: Double, count: Int) -> [Hour] { Array(hourly.filter { $0.time > now }.prefix(count)) }

    /// «+7°», «−4°», «0°».
    public static func degrees(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return "\(rounded > 0 ? "+" : rounded < 0 ? "−" : "")\(abs(rounded))°"
    }
}

/// Погода по коду WMO словами, значком и цветом ячейки.
public struct WeatherCondition: Equatable, Sendable {
    public let text: String
    public let symbol: String
    public let color: TileColor

    public init(code: Int, isDay: Bool) {
        let sky = isDay ? TileColor(red: 0.10, green: 0.45, blue: 0.80) : TileColor(red: 0.12, green: 0.15, blue: 0.35)
        let cloud = TileColor(red: 0.30, green: 0.36, blue: 0.45)
        let rain = TileColor(red: 0.15, green: 0.28, blue: 0.45)
        let snow = TileColor(red: 0.30, green: 0.45, blue: 0.60)
        let (text, symbol, color): (String, String, TileColor) = switch code {
        case 0: ("Ясно", isDay ? "sun.max.fill" : "moon.stars.fill", sky)
        case 1, 2: ("Переменная облачность", isDay ? "cloud.sun.fill" : "cloud.moon.fill", sky)
        case 45, 48: ("Туман", "cloud.fog.fill", cloud)
        case 51...57: ("Морось", "cloud.drizzle.fill", rain)
        case 61...67: ("Дождь", "cloud.rain.fill", rain)
        case 71...77, 85, 86: ("Снег", "cloud.snow.fill", snow)
        case 80...82: ("Ливень", "cloud.heavyrain.fill", rain)
        case 95...99: ("Гроза", "cloud.bolt.rain.fill", TileColor(red: 0.28, green: 0.20, blue: 0.45))
        default: ("Облачно", "cloud.fill", cloud)
        }
        self.text = text
        self.symbol = symbol
        self.color = color.darkened()
    }
}
