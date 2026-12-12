import XCTest
@testable import TopbarCore

final class SystemDockRowTests: XCTestCase {
    private let row = SystemDockRow(main: "dev.topbar.app", tilesPath: "/tiles")
    private let safari = DockApp(bundleId: "com.apple.Safari", path: "/Applications/Safari.app", name: "Safari")

    private func tile(_ bundleId: String?, _ url: String, _ label: String, type: String = "file-tile", extra: [String: Any] = [:]) -> [String: Any] {
        var data: [String: Any] = ["file-label": label, "file-data": ["_CFURLString": url]]
        data["bundle-identifier"] = bundleId
        return ["tile-type": type, "tile-data": data.merging(extra) { $1 }, "GUID": 7]
    }

    func testRowItDidNotMakeComesBackUntouched() {
        let prefs: [String: Any] = [
            "persistent-apps": [tile("com.apple.Safari", "file:///Applications/Safari.app/", "Safari", extra: ["book": Data([1, 2, 3])]),
                                ["tile-type": "flex-spacer-tile", "tile-data": [String: Any](), "GUID": 8]],
            "persistent-others": [tile(nil, "file:///Users/x/Downloads/", "Загрузки", type: "directory-tile", extra: ["showas": 2, "arrangement": 1]),
                                  ["tile-type": "url-tile", "tile-data": ["label": "Сайт", "url": ["_CFURLString": "https://example.com"]], "GUID": 9]],
        ]
        let entries = row.read(prefs, known: [])
        XCTAssertEqual(entries.map(\.id), ["app:com.apple.Safari", "spacer:8", "folder:/Users/x/Downloads", "other:9"])
        let written = row.write(entries)
        XCTAssertEqual(written["persistent-apps"]! as NSArray, prefs["persistent-apps"] as! NSArray)
        XCTAssertEqual(written["persistent-others"]! as NSArray, prefs["persistent-others"] as! NSArray)
    }

    func testNewEntriesSurviveWriteAndRead() {
        let group = DockGroup(id: "a1", name: "Связь", apps: [safari])
        let command = DockCommand(id: "c1", name: "Сервер", command: "true", color: "#1f9d55")
        let entries: [DockEntry] = [.widget(.profile), .app(safari), .widget(.timer), .widget(.events), .widget(.weather), .spacer(number: 4_000_000_000),
                                    .widget(.group(group)), .widget(.command(command)), .folder("/Users/x/Мои проекты")]
        let read = row.read(row.write(entries), known: [group], commands: [command])
        XCTAssertEqual(read.map(\.kind), entries.map(\.kind))
        XCTAssertEqual(read.map(\.id), entries.map(\.id))
    }

    func testWidgetIsKnownByItsPlaceWithoutIdentifier() {
        let entries = row.read(["persistent-apps": [tile(nil, "file:///tiles/claude/%D0%A1.app/", "Сессии Claude")]], known: [])
        XCTAssertEqual(entries, [.widget(.claude)])
    }

    func testWidgetOfDisbandedGroupIsDropped() {
        XCTAssertEqual(row.read(["persistent-apps": [tile("dev.topbar.app.tile.group-gone", "file:///tiles/group-gone/A.app/", "A")]], known: []), [])
    }

    func testRepeatedAppIsTakenOnce() {
        let twice = [tile("com.apple.Safari", "file:///Applications/Safari.app/", "Safari"), tile("com.apple.Safari", "file:///Applications/Safari.app/", "Safari")]
        XCTAssertEqual(row.read(["persistent-apps": twice], known: []).count, 1)
    }

    func testRecentsLoseWhatStandsInTheRow() {
        let prefs = ["recent-apps": [tile("com.apple.Safari", "file:///Applications/Safari.app/", "Safari"), tile("a.b", "file:///Applications/B.app/", "B"),
                                     tile("dev.topbar.app.tile.timer", "file:///tiles/timer/T.app/", "Таймер")]]
        let left = row.recents(prefs, with: [.app(safari)])
        XCTAssertEqual(left.map { ($0["tile-data"] as? [String: Any])?["file-label"] as? String }, ["B"])
    }

    func testSameRowIsShownAndReorderedIsNot() {
        let entries: [DockEntry] = [.app(safari), .widget(.timer), .spacer(number: 5), .folder("/Users/x/Documents")]
        let prefs: [String: Any] = row.write(entries)
        XCTAssertTrue(row.isShown(entries, in: prefs))
        XCTAssertFalse(row.isShown([entries[1], entries[0], entries[2], entries[3]], in: prefs))
        XCTAssertFalse(row.isShown(Array(entries.dropLast()), in: prefs))
    }

    /// Пакет переименованной группы лежит под новым именем: прежняя запись вела бы в пустоту.
    func testRenamedGroupIsNotShownYet() {
        let old = DockGroup(id: "a1", name: "Связь", apps: [safari]), renamed = DockGroup(id: "a1", name: "Общение", apps: [safari])
        let prefs: [String: Any] = row.write([.widget(.group(old))])
        XCTAssertFalse(row.isShown([.widget(.group(renamed))], in: prefs))
        XCTAssertTrue(row.isShown([.widget(.group(DockGroup(id: "a1", name: "Связь", apps: [])))], in: prefs))
    }
}
