import XCTest
@testable import TopbarCore

final class SystemDockBackupTests: XCTestCase {
    func testRestoreWritesPreviousValuesAndDeletesAbsentKeys() {
        let script = SystemDockBackup(autohide: false, delay: nil).restoreScript
        XCTAssertEqual(script, "defaults write com.apple.dock autohide -bool false; defaults delete com.apple.dock autohide-delay; killall Dock")
    }

    func testRestoreKeepsOwnersDelay() {
        let script = SystemDockBackup(autohide: true, delay: 0.5).restoreScript
        XCTAssertTrue(script.contains("autohide -bool true; defaults write com.apple.dock autohide-delay -float 0.5"))
    }

    func testOwnLeftoverValuesAreNotRememberedAsPrevious() {
        let backup = SystemDockBackup(autohide: true, delay: SystemDockBackup.hiddenDelay)
        XCTAssertNil(backup.autohide)
        XCTAssertNil(backup.delay)
    }
}
