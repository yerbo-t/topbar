import XCTest
@testable import TopbarCore

final class DockLayoutTests: XCTestCase {
    private func app(_ id: String) -> DockApp { DockApp(bundleId: id, path: "/Applications/\(id).app", name: id) }

    func testUnpinnedRunningAppsStandAfterSeparatorAndFoldersBeforeTrash() {
        let tiles = DockLayout.tiles(items: [.app(app("a")), .folder(path: "/d")], running: [app("a"), app("z")])
        XCTAssertEqual(tiles.map(\.id), ["app:a", "separator:running", "app:z", "separator:end", "folder:/d", "trash"])
        XCTAssertEqual(tiles.map(\.isRunning), [true, false, true, false, false, false])
    }

    func testGroupedRunningAppIsShownByItsGroupOnly() {
        let group = DockItem.group(DockGroup(id: "g", name: "Г", apps: [app("a"), app("b")]))
        let tiles = DockLayout.tiles(items: [group], running: [app("b")])
        XCTAssertEqual(tiles.map(\.id), ["group:g", "separator:end", "trash"])
        XCTAssertTrue(tiles[0].isRunning)
    }

    func testPinningPutsAppBeforeFoldersOnce() {
        let once = DockLayout.pinning(app("b"), in: [.app(app("a")), .folder(path: "/d")])
        XCTAssertEqual(DockLayout.pinning(app("b"), in: once).map(\.id), ["app:a", "app:b", "folder:/d"])
    }

    func testDraggedTileTakesPlaceOfTarget() {
        let items: [DockItem] = [.app(app("a")), .app(app("b")), .app(app("c"))]
        XCTAssertEqual(DockLayout.moving("app:a", onto: "app:c", in: items).map(\.id), ["app:b", "app:c", "app:a"])
        XCTAssertEqual(DockLayout.moving("app:c", onto: "app:a", in: items).map(\.id), ["app:c", "app:a", "app:b"])
    }

    func testNewGroupStandsWhereTheAppWas() {
        let items: [DockItem] = [.app(app("a")), .app(app("b")), .app(app("c"))]
        let result = DockLayout.grouping(app("b"), into: nil, newId: "g", in: items)
        XCTAssertEqual(result.map(\.id), ["app:a", "group:g", "app:c"])
    }

    func testAppMovedIntoGroupLeavesItsOwnPlaceAndEmptyGroupDisappears() {
        let items: [DockItem] = [.group(DockGroup(id: "g", name: "Г", apps: [app("a")])), .group(DockGroup(id: "h", name: "Х", apps: [app("b")]))]
        let result = DockLayout.grouping(app("b"), into: "g", newId: "unused", in: items)
        XCTAssertEqual(result, [.group(DockGroup(id: "g", name: "Г", apps: [app("a"), app("b")]))])
    }

    func testNewEmptyGroupSurvivesChangesToOtherApps() {
        let items = DockLayout.adding(.group(DockGroup(id: "g", name: "Г", apps: [])), to: [.app(app("a"))])
        XCTAssertEqual(DockLayout.taking("a", from: items).map(\.id), ["group:g"])
    }

    func testUngroupingPutsAppsBack() {
        let items: [DockItem] = [.group(DockGroup(id: "g", name: "Г", apps: [app("a"), app("b")])), .music]
        XCTAssertEqual(DockLayout.ungrouping("g", in: items).map(\.id), ["app:a", "app:b", "music"])
    }
}
