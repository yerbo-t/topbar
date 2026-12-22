import XCTest
@testable import TopbarCore

final class TerminalTabTests: XCTestCase {
    private let surface = "ABB01AAF-2A23-4F5E-A9CE-CAFDEEBF53AC"

    private func session(host: String) -> Session {
        Session(sessionId: "a", projectRoot: "/w/a", project: "a", branch: nil, status: .working, currentAction: "",
                pid: 1, processStartedAt: nil, hostApp: host, tty: nil, hints: [:], permissionMode: nil,
                firstSeenAt: Fx.t0, lastEventAt: Fx.t0, running: [], unseenDone: false, queue: [])
    }

    private func cmuxSession(_ hint: String?) -> Session {
        var s = session(host: "cmux")
        s.hostBundleId = TerminalHost.cmux
        s.tty = "ttys004"
        s.hints = hint.map { ["CMUX_SURFACE_ID": $0] } ?? [:]
        return s
    }

    func testCmuxKeyIsSurfaceId() {
        XCTAssertEqual(TerminalTab.key(for: cmuxSession(surface.lowercased()), bundleId: TerminalHost.cmux), surface)
    }

    func testCmuxWithoutSurfaceIdHasNoKey() {
        XCTAssertNil(TerminalTab.key(for: cmuxSession(nil), bundleId: TerminalHost.cmux))
    }

    func testCmuxSurfaceIdThatIsNotUUIDIsRejected() {
        // Значение подставляется в AppleScript: всё, кроме UUID, отбрасывается.
        XCTAssertNil(TerminalTab.key(for: cmuxSession("\" & (do shell script \"id\") & \""), bundleId: TerminalHost.cmux))
    }

    func testTtyKeyIsDevicePath() {
        var s = session(host: "Ghostty")
        s.tty = "ttys004"
        XCTAssertEqual(TerminalTab.key(for: s, bundleId: "com.mitchellh.ghostty"), "/dev/ttys004")
        s.tty = nil
        XCTAssertNil(TerminalTab.key(for: s, bundleId: "com.mitchellh.ghostty"))
    }

    func testWatchPolicyComparesCmuxSurface() {
        let s = cmuxSession(surface)
        XCTAssertTrue(WatchPolicy.isWatching(s, frontmostBundleId: TerminalHost.cmux, focusedKey: surface))
        XCTAssertFalse(WatchPolicy.isWatching(s, frontmostBundleId: TerminalHost.cmux, focusedKey: "7ADAFF00-C9C1-43C6-B12F-54FCA46B0C87"))
        XCTAssertFalse(WatchPolicy.isWatching(s, frontmostBundleId: TerminalHost.cmux, focusedKey: "none"),
                       "в фокусе не терминал")
    }

    func testSurfaceIdChangeIsVisibleToInterface() {
        let a = cmuxSession(surface)
        let b = cmuxSession("7ADAFF00-C9C1-43C6-B12F-54FCA46B0C87")
        XCTAssertFalse(a.sameForDisplay(as: b))
    }

    func testCmuxBundleIdGivesName() {
        XCTAssertEqual(TerminalHost.name(termProgram: "ghostty", bundleId: "com.cmuxterm.app"), "cmux")
    }
}
