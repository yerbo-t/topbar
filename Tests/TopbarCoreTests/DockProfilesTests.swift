import XCTest
@testable import TopbarCore

final class DockProfilesTests: XCTestCase {
    func testStartsWithOneActiveProfileMadeOfEarlierSettings() {
        let book = DockProfiles(items: [.music])
        XCTAssertEqual(book.profiles.count, 1)
        XCTAssertEqual(book.active.items, [.music])
        XCTAssertEqual(book.active.name, DockProfiles.firstName)
    }

    func testNewProfileCopiesActiveAndBecomesActive() {
        var book = DockProfiles(items: [.music])
        book.add(id: "w", name: "Работа")
        XCTAssertEqual(book.activeId, "w")
        XCTAssertEqual(book.active.items, [.music])
    }

    func testChangingActiveProfileDoesNotTouchOthers() {
        var book = DockProfiles(items: [.music])
        book.add(id: "w", name: "Работа")
        book.active.items = []
        book.select("main")
        XCTAssertEqual(book.active.items, [.music])
    }

    func testRepeatedNameGetsNumber() {
        var book = DockProfiles()
        book.add(id: "a", name: "Дом")
        book.add(id: "b", name: "Дом")
        XCTAssertEqual(book.profiles.map(\.name), [DockProfiles.firstName, "Дом", "Дом 2"])
    }

    func testRemovingActiveProfileSelectsNeighbourAndLastOneStays() {
        var book = DockProfiles()
        book.add(id: "w", name: "Работа")
        book.remove("w")
        XCTAssertEqual(book.activeId, "main")
        book.remove("main")
        XCTAssertEqual(book.profiles.count, 1)
    }

    func testUnknownActiveIdAndEmptyListAreRepaired() throws {
        var book = DockProfiles()
        book.add(id: "w", name: "Работа")
        let json = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
            .replacingOccurrences(of: #""activeId":"w""#, with: #""activeId":"нет""#)
        XCTAssertEqual(try JSONDecoder().decode(DockProfiles.self, from: Data(json.utf8)).activeId, "main")
        let empty = try JSONDecoder().decode(DockProfiles.self, from: Data(#"{"profiles":[],"activeId":"x"}"#.utf8))
        XCTAssertEqual(empty, DockProfiles())
    }

    /// Откат на прежнюю сборку не должен стирать ряд из-за виджета, которого она не знает.
    func testItemFromNewerVersionIsSkippedAndTheRowSurvives() throws {
        let stored = #"{"profiles":[{"id":"main","name":"Основной","items":[{"music":{}},{"weather":{}}],"style":{}}],"activeId":"main"}"#
        let book = try JSONDecoder().decode(DockProfiles.self, from: Data(stored.utf8))
        XCTAssertEqual(book.active.items, [.music])
    }
}
