import XCTest
@testable import TopbarCore

/// Строки — в том виде, в каком их пишет Claude Code 2.1.337.
final class InterruptReaderTests: XCTestCase {
    func journal(_ lines: [String]) throws -> String {
        let url = Fx.tempDir().appendingPathComponent("s.jsonl")
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        return url.path
    }

    func reply(_ text: String, at stamp: String, sidechain: Bool = false) -> String {
        #"{"isSidechain":\#(sidechain),"type":"user","message":{"role":"user","content":[{"type":"text","text":"\#(text)"}]},"timestamp":"\#(stamp)"}"#
    }

    let first = "2026-12-10T22:13:41.808Z"
    let second = "2026-12-10T22:15:36.863Z"

    func testGivesTheLatestInterrupt() throws {
        let path = try journal([
            reply("[Request interrupted by user for tool use]", at: first),
            reply("[Request interrupted by user]", at: second),
            #"{"type":"ai-title","aiTitle":"Rivers"}"#,
        ])
        XCTAssertEqual(try XCTUnwrap(InterruptReader.lastInterrupt(at: path)).timeIntervalSince1970, 1796940936.863, accuracy: 0.001)
    }

    func testInterruptedSubagentIsNotTheSession() throws {
        let path = try journal([
            #"{"isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"[Request interrupted by user for tool use]","is_error":true,"tool_use_id":"t"}]},"timestamp":"\#(first)"}"#,
            reply("[Request interrupted by user]", at: second, sidechain: true),
        ])
        XCTAssertNil(InterruptReader.lastInterrupt(at: path))
    }

    func testTheSameWordsInsideATextAreNotAnInterrupt() throws {
        let path = try journal([reply("why [Request interrupted by user] shows up?", at: first)])
        XCTAssertNil(InterruptReader.lastInterrupt(at: path))
    }

    func testNoJournalGivesNil() {
        XCTAssertNil(InterruptReader.lastInterrupt(at: "/nonexistent/s.jsonl"))
    }
}
