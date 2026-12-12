import XCTest
@testable import TopbarCore

final class SystemDockProfilesTests: XCTestCase {
    private func app(_ id: String) -> DockEntry { .app(DockApp(bundleId: id, path: "/Applications/\(id).app", name: id)) }
    private var book: SystemDockProfiles { SystemDockProfiles(entries: [app("a"), app("b"), .folder("/x")], size: 128) }

    func testNewProfileCopiesActiveAndBecomesActive() {
        var book = book
        book.add(id: "2", name: "Основной", size: 58)
        XCTAssertEqual(book.active.name, "Основной 2")
        XCTAssertEqual(book.active.entries, book.original.entries)
        XCTAssertEqual(book.active.size, 58)
        XCTAssertNotEqual(book.active.color, book.original.color)
    }

    func testEntryFromANewerVersionIsSkippedNotTheWholeBook() throws {
        var book = book
        book.insert(.widget(.weather))
        var json = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        json = json.replacingOccurrences(of: #""weather":{}"#, with: #""radar":{}"#)
        let read = try JSONDecoder().decode(SystemDockProfiles.self, from: Data(json.utf8))
        XCTAssertEqual(read.active.entries, self.book.active.entries)
        XCTAssertEqual(read.original, book.original)
    }

    func testShortcutDigitPicksProfileByOrder() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        XCTAssertEqual(book.id(forShortcut: 1), "main")
        XCTAssertEqual(book.id(forShortcut: 2), "2")
        XCTAssertNil(book.id(forShortcut: 3))
        XCTAssertNil(book.id(forShortcut: 0))
        XCTAssertEqual(book.shortcut(of: "2"), "⌃⌥2")
    }

    func testEditsTouchOnlyActiveProfileAndKeepOriginal() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        book.removeEntry("app:a")
        XCTAssertEqual(book.original.entries.count, 3)
        book.select("main")
        XCTAssertTrue(book.contains("app:a"))
        book.removeEntry("app:b")
        XCTAssertEqual(book.original.entries.count, 3)
    }

    func testInsertKeepsFoldersOnTheRightAndProfileFirst() {
        var book = book
        book.insert(app("c"))
        book.insert(.widget(.profile))
        book.insert(.folder("/y"))
        book.insert(app("c"))
        XCTAssertEqual(book.active.entries.map(\.id), ["widget:profile", "app:a", "app:b", "app:c", "folder:/x", "folder:/y"])
    }

    func testInsertIntoRowOfFoldersOnly() {
        var book = SystemDockProfiles(entries: [.folder("/x")], size: nil)
        book.insert(app("a"))
        XCTAssertEqual(book.active.entries.map(\.id), ["app:a", "folder:/x"])
    }

    func testMoveStaysOnItsSideOfTheLine() {
        var book = book
        book.move("app:a", onto: "app:b")
        XCTAssertEqual(book.active.entries.map(\.id), ["app:b", "app:a", "folder:/x"])
        book.move("app:b", onto: "folder:/x")
        XCTAssertEqual(book.active.entries.map(\.id), ["app:b", "app:a", "folder:/x"])
    }

    func testGroupIsSharedByProfiles() {
        var book = book
        var group = DockGroup(id: "g", name: "Связь", apps: [])
        book.insert(.widget(.group(group)))
        book.add(id: "2", name: "Отдых", size: nil)
        group.name = "Чаты"
        book.update(group)
        XCTAssertEqual(book.profiles.map { $0.widgets }, [[.group(group)], [.group(group)]])
        XCTAssertEqual(book.groups, [group])
    }

    func testLastProfileStaysAndRemovingActiveSelectsNeighbour() {
        var book = book
        book.remove("main")
        XCTAssertEqual(book.profiles.count, 1)
        book.add(id: "2", name: "Отдых", size: nil)
        book.remove("2")
        XCTAssertEqual(book.activeId, "main")
    }

    func testStoredBookReadsBack() throws {
        var book = book
        book.insert(.widget(.claude))
        XCTAssertEqual(try JSONDecoder().decode(SystemDockProfiles.self, from: JSONEncoder().encode(book)), book)
    }
}
