import XCTest
@testable import TopbarCore

final class InstalledAppsTests: XCTestCase {
    private func makeApp(_ name: String, id: String?, in directory: String) throws {
        let contents = directory + "/\(name).app/Contents"
        try FileManager.default.createDirectory(atPath: contents, withIntermediateDirectories: true)
        if let id { (["CFBundleIdentifier": id] as NSDictionary).write(toFile: contents + "/Info.plist", atomically: true) }
    }

    func testListsAppsByNameSkippingBrokenAndRepeated() throws {
        let first = Fx.tempDir().path, second = Fx.tempDir().path
        try makeApp("beta", id: "b", in: first)
        try makeApp("Alpha", id: "a", in: second)
        try makeApp("Копия", id: "b", in: second)
        try makeApp("Пусто", id: nil, in: first)
        let apps = InstalledApps.scan([first, second, first + "/нет"])
        XCTAssertEqual(apps.map(\.name), ["Alpha", "beta"])
        XCTAssertEqual(apps.last?.path, first + "/beta.app")
    }

    func testSearchIgnoresCaseAndEmptyQueryKeepsAll() {
        let apps = [DockApp(bundleId: "a", path: "/a", name: "Telegram"), DockApp(bundleId: "b", path: "/b", name: "Safari")]
        XCTAssertEqual(InstalledApps.matching("tele", in: apps).map(\.name), ["Telegram"])
        XCTAssertEqual(InstalledApps.matching("  ", in: apps), apps)
    }
}
