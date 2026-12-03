import XCTest
@testable import TopbarCore

final class StatusLineInstallerTests: XCTestCase {
    private let bridge = "/Users/x/Library/Application Support/topbar/bin/topbar-hook"
    private func settings(_ json: String) -> Data { Data(json.utf8) }
    private func statusLine(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["statusLine"] as? [String: Any]
    }

    func testWrapsExistingCommandAndKeepsOtherSettings() throws {
        let new = try StatusLineInstaller.install(into: settings(#"{"statusLine":{"type":"command","command":"my-line --x","padding":0,"refreshInterval":10}}"#), bridgePath: bridge)
        let line = try XCTUnwrap(statusLine(new))
        XCTAssertTrue((line["command"] as? String ?? "").contains("(my-line --x\n)"))
        XCTAssertEqual(line["refreshInterval"] as? Int, 10)
        XCTAssertTrue(StatusLineInstaller.isInstalled(in: new))
    }

    func testRemoveGivesBackTheOriginalCommand() throws {
        let old = settings(#"{"statusLine":{"type":"command","command":"a | b # note"}}"#)
        let removed = try StatusLineInstaller.remove(from: StatusLineInstaller.install(into: old, bridgePath: bridge))
        XCTAssertEqual(statusLine(removed)?["command"] as? String, "a | b # note")
        XCTAssertFalse(StatusLineInstaller.isInstalled(in: removed))
    }

    func testInstallTwiceDoesNotWrapTwice() throws {
        let once = try StatusLineInstaller.install(into: settings(#"{"statusLine":{"type":"command","command":"line"}}"#), bridgePath: bridge)
        XCTAssertEqual(try StatusLineInstaller.install(into: once, bridgePath: bridge), once)
    }

    func testWithoutStatusLineRemoveLeavesNone() throws {
        let new = try StatusLineInstaller.install(into: nil, bridgePath: bridge)
        XCTAssertTrue(StatusLineInstaller.isInstalled(in: new))
        XCTAssertNil(statusLine(try StatusLineInstaller.remove(from: new)))
    }

    func testStatusLineOfUnexpectedShapeIsLeftAlone() {
        XCTAssertThrowsError(try StatusLineInstaller.install(into: settings(#"{"statusLine":"text"}"#), bridgePath: bridge))
    }

    /// Главное обещание: строка статуса владельца печатает то же, что и раньше, — и когда моста уже нет.
    func testWrappedCommandPassesInputThroughWithAndWithoutTheBridge() throws {
        let dir = Fx.tempDir()
        let fake = dir.appendingPathComponent("fake bridge").path
        try "#!/bin/sh\ncat\n".write(toFile: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        for path in [fake, dir.appendingPathComponent("нет такого").path] {
            let new = try StatusLineInstaller.install(into: settings(#"{"statusLine":{"type":"command","command":"tr a-z A-Z; echo !"}}"#), bridgePath: path)
            XCTAssertEqual(try run(XCTUnwrap(statusLine(new)?["command"] as? String), input: "abc"), "ABC!\n")
        }
    }

    private func run(_ command: String, input: String) throws -> String {
        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self)
    }
}
