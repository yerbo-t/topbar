import XCTest
@testable import TopbarCore

final class LyricsTests: XCTestCase {
    func testParsesTimesAndSkipsMetadata() {
        let lines = Lyrics.parse("[ar:Кто-то]\n[00:01.50] раз\n[01:02.00]два\n[00:10.00]\nбез времени")
        XCTAssertEqual(lines, [.init(time: 1.5, text: "раз"), .init(time: 10, text: ""), .init(time: 62, text: "два")])
    }

    func testImpossibleTimesFromTheServiceAreSkipped() {
        XCTAssertEqual(Lyrics.parse("[999999999999999999:00.00] а\n[00:inf] б\n[00:nan] в\n[-1:00.00] г"), [])
    }

    func testWindowsLineEndings() {
        XCTAssertEqual(Lyrics.parse("[00:01.00] раз\r\n[00:02.00] два\r\n").map(\.text), ["раз", "два"])
    }

    func testRepeatedLineHasSeveralTimes() {
        XCTAssertEqual(Lyrics.parse("[00:30.00][00:05.00] припев").map(\.time), [5, 30])
    }

    func testCurrentLineFollowsPosition() {
        let lines = [Lyrics.Line(time: 5, text: "a"), .init(time: 10, text: "b")]
        XCTAssertNil(Lyrics.currentIndex(lines, at: 1))
        XCTAssertEqual(Lyrics.currentIndex(lines, at: 9.9), 0)
        XCTAssertEqual(Lyrics.currentIndex(lines, at: 10), 1)
    }

    func testRecordPrefersTimedLinesThenPlain() {
        XCTAssertEqual(Lyrics.make(.init(plainLyrics: "a", syncedLyrics: "[00:01.00] a")), .synced([.init(time: 1, text: "a")]))
        XCTAssertEqual(Lyrics.make(.init(plainLyrics: "a\nb")), .plain(["a", "b"]))
        XCTAssertEqual(Lyrics.make(.init(instrumental: true)), .instrumental)
        XCTAssertNil(Lyrics.make(.init(plainLyrics: "  ")))
    }

    func testSearchSkipsOtherVersionsAndPrefersTimed() {
        let records: [Lyrics.Record] = [.init(duration: 300, syncedLyrics: "[00:01.00] другая"), .init(duration: 200, plainLyrics: "без времени"),
                                        .init(duration: 203, syncedLyrics: "[00:01.00] своя")]
        XCTAssertEqual(Lyrics.best(records, duration: 200), .synced([.init(time: 1, text: "своя")]))
    }

    func testFirstArtistOfAList() {
        XCTAssertEqual(Lyrics.firstArtist("Justice, The Weeknd, Gesaffelstein"), "Justice")
        XCTAssertEqual(Lyrics.firstArtist("Queen"), "Queen")
    }
}
