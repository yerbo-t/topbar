import XCTest
@testable import TopbarCore

final class WeatherTests: XCTestCase {
    private let forecast = Data("""
    {"utc_offset_seconds":3600,
     "current":{"time":1796299200,"temperature_2m":6.7,"apparent_temperature":-4.4,"relative_humidity_2m":86,"weather_code":3,"is_day":0},
     "hourly":{"time":[1796295600,1796299200,1796302800,1796306400,1796310000,1796313600],"temperature_2m":[6,6.7,7,8,9,10],"weather_code":[0,3,61,71,95,0],"is_day":[1,1,1,0,0,0]},
     "daily":{"time":[1796252400,1796338800],"weather_code":[3,61],"temperature_2m_max":[8.4,5.1],"temperature_2m_min":[1.2,-0.4]}}
    """.utf8)

    func testReadsCurrentWeatherDaysAndOffset() throws {
        let report = try XCTUnwrap(WeatherReport(data: forecast))
        XCTAssertEqual(report.temperature, 6.7)
        XCTAssertEqual(report.feelsLike, -4.4)
        XCTAssertEqual(report.humidity, 86)
        XCTAssertEqual(report.code, 3)
        XCTAssertFalse(report.isDay)
        XCTAssertEqual(report.utcOffset, 3600)
        XCTAssertEqual(report.days.map(\.high), [8.4, 5.1])
        XCTAssertEqual(report.days.map(\.low), [1.2, -0.4])
    }

    func testNextHoursStartAfterNow() throws {
        let report = try XCTUnwrap(WeatherReport(data: forecast))
        XCTAssertEqual(report.hours(after: 1796299200, count: 3).map(\.code), [61, 71, 95])
    }

    /// Ночные часы не должны рисоваться солнцем.
    func testEachHourKnowsWhetherItIsDaylight() throws {
        let report = try XCTUnwrap(WeatherReport(data: forecast))
        XCTAssertEqual(report.hours(after: 1796299200, count: 3).map(\.isDay), [true, false, false])
    }

    func testBrokenReplyGivesNothing() {
        XCTAssertNil(WeatherReport(data: Data(#"{"error":true,"reason":"x"}"#.utf8)))
        XCTAssertNil(WeatherReport(data: Data("<html>".utf8)))
    }

    func testDegreesCarryTheirSignAndZeroHasNone() {
        XCTAssertEqual(WeatherReport.degrees(6.7), "+7°")
        XCTAssertEqual(WeatherReport.degrees(-4.4), "−4°")
        XCTAssertEqual(WeatherReport.degrees(-0.4), "0°")
    }

    func testConditionNamesTheSkyAndChangesSymbolAtNight() {
        XCTAssertEqual(WeatherCondition(code: 0, isDay: true).text, "Ясно")
        XCTAssertEqual(WeatherCondition(code: 0, isDay: true).symbol, "sun.max.fill")
        XCTAssertEqual(WeatherCondition(code: 0, isDay: false).symbol, "moon.stars.fill")
        XCTAssertEqual(WeatherCondition(code: 63, isDay: true).text, "Дождь")
        XCTAssertEqual(WeatherCondition(code: 75, isDay: true).text, "Снег")
        XCTAssertEqual(WeatherCondition(code: 99, isDay: true).text, "Гроза")
        XCTAssertEqual(WeatherCondition(code: 1234, isDay: true).text, "Облачно")
    }

    func testFoundCitiesCarryTheirRegionToTellThemApart() {
        let data = Data(#"{"results":[{"name":"Берлин","latitude":52.52437,"longitude":13.41053,"country":"Германия","admin1":"Берлин"},{"name":"Берлин","latitude":44.46867,"longitude":-71.18508,"country":"США","admin1":"Нью-Гэмпшир"}]}"#.utf8)
        XCTAssertEqual(WeatherCity.found(in: data).map(\.place), ["Германия", "Нью-Гэмпшир, США"])
        XCTAssertEqual(WeatherCity.found(in: data).first?.name, "Берлин")
    }

    func testNothingFoundGivesNoCities() {
        XCTAssertEqual(WeatherCity.found(in: Data(#"{"generationtime_ms":0.1}"#.utf8)), [])
    }

    func testRequestsCarryOnlyTheNameOrRoundedCoordinates() {
        XCTAssertEqual(WeatherCity.searchURL("Алма Ата")?.host, "geocoding-api.open-meteo.com")
        XCTAssertTrue(WeatherCity.searchURL("A&B")!.absoluteString.contains("name=A%26B"))
        let url = WeatherCity(name: "Берлин", place: "Германия", latitude: 52.52437, longitude: 13.41053).forecastURL!.absoluteString
        XCTAssertTrue(url.hasPrefix("https://api.open-meteo.com/v1/forecast?latitude=52.52&longitude=13.41&"))
        XCTAssertFalse(url.contains("name="))
    }
}
