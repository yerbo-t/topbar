import XCTest
@testable import TopbarCore

final class SystemDockBackupTests: XCTestCase {
    private func before(autohide: Bool? = nil, delay: Double? = nil, orientation: String? = nil,
                        stored: SystemDockBackup? = nil) -> SystemDockBackup {
        .before(autohide: autohide, delay: delay, orientation: orientation, stored: stored)
    }

    func testRestoreWritesPreviousValuesAndDeletesAbsentKeys() {
        let script = SystemDockBackup(autohide: false, delay: nil).restoreScript
        XCTAssertEqual(script, "defaults write com.apple.dock autohide -bool false; defaults delete com.apple.dock autohide-delay; killall Dock")
    }

    func testRestoreKeepsOwnersDelay() {
        let script = SystemDockBackup(autohide: true, delay: 0.5).restoreScript
        XCTAssertTrue(script.contains("autohide -bool true; defaults write com.apple.dock autohide-delay -float 0.5"))
    }

    func testDockAtTheBottomIsMovedAside() {
        XCTAssertEqual(before(orientation: nil).movedAside, true)
        XCTAssertEqual(before(orientation: "bottom").movedAside, true)
    }

    func testDockAlreadyOnASideStaysThere() {
        XCTAssertEqual(before(orientation: "left").movedAside, false)
        XCTAssertEqual(before(orientation: "right").movedAside, false)
    }

    func testRestorePutsMovedDockBackToTheBottom() {
        let script = SystemDockBackup(autohide: nil, delay: nil, movedAside: true).restoreScript
        XCTAssertTrue(script.hasSuffix("defaults delete com.apple.dock orientation; killall Dock"))
    }

    func testRestoreDoesNotTouchSideThatWasNotMoved() {
        XCTAssertFalse(SystemDockBackup(autohide: nil, delay: nil, movedAside: false).restoreScript.contains("orientation"))
    }

    func testOwnLeftoverValuesAreNotRememberedAsPrevious() {
        let backup = before(autohide: true, delay: SystemDockBackup.hiddenDelay, orientation: "left")
        XCTAssertNil(backup.autohide)
        XCTAssertNil(backup.delay)
        XCTAssertEqual(backup.movedAside, true)
    }

    func testStoredBackupIsKeptWhileDockIsStillHiddenByUs() {
        let stored = SystemDockBackup(autohide: false, delay: 0.5, movedAside: true)
        XCTAssertEqual(before(autohide: true, delay: SystemDockBackup.hiddenDelay, orientation: "left", stored: stored), stored)
    }

    func testStoredBackupIsDroppedOnceTheSystemDockIsBack() {
        let stored = SystemDockBackup(autohide: false, delay: 0.5, movedAside: true)
        XCTAssertEqual(before(autohide: true, orientation: "right", stored: stored),
                       SystemDockBackup(autohide: true, delay: nil, movedAside: false))
    }

    func testBackupOfOlderVersionLearnsThatDockIsStillAtTheBottom() {
        let stored = SystemDockBackup(autohide: false, delay: nil)
        XCTAssertEqual(before(autohide: true, delay: SystemDockBackup.hiddenDelay, stored: stored).movedAside, true)
    }

    func testBackupOfOlderVersionKeepsOwnersSideDock() {
        let stored = SystemDockBackup(autohide: false, delay: nil)
        XCTAssertEqual(before(autohide: true, delay: SystemDockBackup.hiddenDelay, orientation: "left", stored: stored).movedAside, false)
    }

    func testBackupStoredByOlderVersionStillDecodes() throws {
        let backup = try JSONDecoder().decode(SystemDockBackup.self, from: Data(#"{"autohide":false}"#.utf8))
        XCTAssertEqual(backup, SystemDockBackup(autohide: false, delay: nil))
    }
}
