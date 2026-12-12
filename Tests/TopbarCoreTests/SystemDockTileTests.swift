import XCTest
@testable import TopbarCore

final class SystemDockTileTests: XCTestCase {
    private let app = DockApp(bundleId: "com.apple.Safari", path: "/Applications/Safari.app", name: "Safari")
    private func group(_ id: String, _ name: String) -> DockGroup {
        DockGroup(id: id, name: name, apps: [app])
    }

    func testGroupBecomesATileNamedAfterIt() {
        let tile = SystemDockTile(.group(group("a", "Работа")))
        XCTAssertEqual(tile.id, "group-a")
        XCTAssertEqual(tile.config.apps, [app])
        XCTAssertEqual(tile.appName, "Работа.app")
    }

    func testNameWithSlashOrDotStaysAUsableFileName() {
        XCTAssertEqual(SystemDockTile.fileName("  .Дом/Работа: 1 "), "Дом-Работа- 1")
        XCTAssertEqual(SystemDockTile.fileName(" .. "), "Группа")
    }

    func testBundleIdentifierFollowsTheMainApp() {
        let tile = SystemDockTile(id: SystemDockTile.id(forGroup: "AB 1_я"), config: SystemDockTileConfig(kind: .group, name: "x"))
        XCTAssertEqual(tile.bundleIdentifier(main: "dev.topbar.app"), "dev.topbar.app.tile.group-AB-1--")
    }

    func testInfoPlistPointsToTheConfig() {
        let tile = SystemDockTile(id: "timer", config: SystemDockTileConfig(kind: .timer, name: "Таймер"))
        let plist = tile.infoPlist(main: "m", configPath: "/x/config.json")
        XCTAssertEqual(plist[SystemDockTile.configKey] as? String, "/x/config.json")
        XCTAssertEqual(plist["CFBundleName"] as? String, "Таймер")
    }

    func testStampChangesWithTheAppsAndWithTheProgram() {
        var tile = SystemDockTile(id: "group-a", config: SystemDockTileConfig(kind: .group, name: "Работа"))
        let old = tile.stamp(program: "1")
        XCTAssertEqual(tile.stamp(program: "1"), old)
        XCTAssertNotEqual(tile.stamp(program: "2"), old)
        tile.config.apps = [app]
        XCTAssertNotEqual(tile.stamp(program: "1"), old)
    }

    func testOnlyBundlesOfVanishedGroupsAreOrphans() {
        XCTAssertEqual(SystemDockTile.orphans(["timer", "group-a", "group-gone"], groups: [group("a", "Работа")]), ["group-gone"])
    }

    func testCommandTileCarriesColourAndIdButNotTheCommand() throws {
        let command = DockCommand(id: "c1", name: "", command: "secret-token-call", color: "#1f9d55")
        let tile = SystemDockTile(.command(command))
        XCTAssertEqual(tile.id, "command-c1")
        XCTAssertEqual(tile.appName, "Свой виджет.app")
        XCTAssertEqual(tile.config.color, "#1f9d55")
        XCTAssertEqual(tile.config.commandId, "c1")
        XCTAssertFalse(tile.stamp(program: "1").contains("secret-token-call"))
        XCTAssertEqual(SystemDockTile.orphans(["command-c1", "command-gone"], groups: [], commands: [command]), ["command-gone"])
    }
}
