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

    func testMovedProfileTakesTheShortcutOfItsNewPlace() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        book.add(id: "3", name: "Созвоны", size: nil)
        book.moveProfile("3", onto: "main")
        XCTAssertEqual(book.profiles.map(\.id), ["3", "main", "2"])
        XCTAssertEqual(book.shortcut(of: "3"), "⌃⌥1")
        XCTAssertEqual(book.activeId, "3")
        book.moveProfile("3", onto: "2")
        XCTAssertEqual(book.profiles.map(\.id), ["main", "2", "3"])
    }

    func testMovingAnUnknownProfileChangesNothing() {
        var book = book
        book.add(id: "2", name: "Отдых", size: nil)
        book.moveProfile("нет", onto: "main")
        book.moveProfile("2", onto: "нет")
        XCTAssertEqual(book.profiles.map(\.id), ["main", "2"])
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

    func testCommandOutlivesTheRowAndIsSharedByProfiles() throws {
        var book = book
        var command = book.addCommand(id: "c", name: "Сервер")
        book.add(id: "2", name: "Отдых", size: nil)
        command.command = "curl -s example.com"
        command.name = " "
        book.update(command)
        command.name = "Свой виджет"
        XCTAssertEqual(book.profiles.map { $0.widgets }, [[.command(command)], [.command(command)]])
        book.removeEntry(DockEntry.widget(.command(command)).id)
        book.select("main")
        book.removeEntry(DockEntry.widget(.command(command)).id)
        XCTAssertEqual(book.commands, [command])
        XCTAssertEqual(try JSONDecoder().decode(SystemDockProfiles.self, from: JSONEncoder().encode(book)), book)
        book.insert(.widget(.command(command)))
        book.deleteCommand("c")
        XCTAssertEqual(book.commands, [])
        XCTAssertEqual(book.active.widgets, [])
    }

    func testBookWrittenBeforeCommandsStillReads() throws {
        var json = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        json = json.replacingOccurrences(of: #","commands":[]"#, with: "").replacingOccurrences(of: #""commands":[],"#, with: "")
        XCTAssertFalse(json.contains("commands"))
        XCTAssertEqual(try JSONDecoder().decode(SystemDockProfiles.self, from: Data(json.utf8)), book)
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
