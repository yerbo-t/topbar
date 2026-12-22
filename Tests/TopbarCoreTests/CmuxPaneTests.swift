import XCTest
@testable import TopbarCore

final class CmuxPaneTests: XCTestCase {
    /// Цепочка процессов: pid → (родитель, имя, tty).
    private func isInPane(_ table: [Int32: (Int32, String, String?)], from pid: Int32) -> Bool {
        ProcessProbe.isInCmuxPane(pid: pid, parentOf: { table[$0]?.0 }, nameOf: { table[$0]?.1 }, ttyOf: { table[$0]?.2 })
    }

    func testProcessOnThePaneTtyIsInThePane() {
        XCTAssertTrue(isInPane([10: (1, "cmux", nil), 11: (10, "login", "ttys001"), 12: (11, "zsh", "ttys001"),
                                13: (12, "claude", "ttys001")], from: 13))
    }

    func testNestedTerminalIsNotThePane() {
        // `:terminal` в nvim, `script`: свой pty, а переменная `CMUX_SURFACE_ID` — от внешней панели.
        XCTAssertFalse(isInPane([10: (1, "cmux", nil), 11: (10, "login", "ttys001"), 12: (11, "nvim", "ttys001"),
                                 13: (12, "claude", "ttys007")], from: 13))
    }

    func testDetachedServerIsNotThePane() {
        XCTAssertFalse(isInPane([12: (1, "tmux", nil), 13: (12, "claude", "ttys007")], from: 13))
    }

    func testDeepWrapperChainIsStillFound() {
        var table: [Int32: (Int32, String, String?)] = [10: (1, "cmux", nil), 11: (10, "login", "ttys001")]
        for pid: Int32 in 12...24 { table[pid] = (pid - 1, "sh", "ttys001") }
        XCTAssertTrue(isInPane(table, from: 24))
    }
}
