import XCTest
@testable import TopbarCore

final class DockImportTests: XCTestCase {
    private func tile(_ bundleId: String, _ url: String, _ label: String) -> [String: Any] {
        ["tile-type": "file-tile", "tile-data": ["bundle-identifier": bundleId, "file-label": label, "file-data": ["_CFURLString": url]]]
    }

    func testTakesFinderPinnedAppsSpacersAndFolders() {
        let items = DockImport.items(from: [
            "persistent-apps": [tile("com.apple.Safari", "file:///Applications/Safari.app/", "Safari"), ["tile-type": "small-spacer-tile"]],
            "persistent-others": [["tile-type": "directory-tile", "tile-data": ["file-data": ["_CFURLString": "file:///Users/x/Downloads/"]]]],
        ])
        XCTAssertEqual(items, [
            .app(.finder),
            .app(DockApp(bundleId: "com.apple.Safari", path: "/Applications/Safari.app", name: "Safari")),
            .spacer(id: "imported-1"),
            .folder(path: "/Users/x/Downloads"),
        ])
    }

    func testDecodesPercentEncodedPath() {
        let items = DockImport.items(from: ["persistent-apps": [tile("a.b", "file:///Applications/Visual%20Studio%20Code.app/", "Code")]])
        XCTAssertEqual(items.last, .app(DockApp(bundleId: "a.b", path: "/Applications/Visual Studio Code.app", name: "Code")))
    }

    func testSkipsBrokenAndRepeatedEntries() {
        let items = DockImport.items(from: ["persistent-apps": [
            ["tile-type": "file-tile"], tile("a.b", "https://example.com/x.app", "Web"),
            tile("c.d", "file:///Applications/D.app/", "D"), tile("c.d", "file:///Applications/D.app/", "D"),
        ]])
        XCTAssertEqual(items.map(\.id), ["app:com.apple.finder", "app:c.d"])
    }
}
