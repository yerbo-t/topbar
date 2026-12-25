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

    private let file = """
    version: '1.0'
    metadata:
      title: t
    lines:
    - text: раз два
      start_ms: 1000
      end_ms: 2000
      words:
      - text: 'раз '
        start_ms: 1000
      - text: два
        start_ms: 1500
    - text: it's
      start_ms: 3000
      words:
      - text: 'it''s'
        start_ms: 3000
    - text: не сходится
      start_ms: 4000
      words:
      - text: другое
        start_ms: 4000
    plain: |
      раз два
    """

    func testReadsWordTimesFromLyricsfile() {
        let lines = Lyrics.parseWords(file)
        XCTAssertEqual(lines.map(\.time), [1, 3, 4])
        XCTAssertEqual(lines[0].words, [.init(time: 1, text: "раз "), .init(time: 1.5, text: "два")])
        XCTAssertEqual(lines[1].words.map(\.text), ["it's"])
        XCTAssertEqual(lines[2].words, [], "слова не складываются в строку — строка без слов")
    }

    func testWordTimedRecordRanksAboveLineTimed() {
        let words = Lyrics.Record(duration: 100, syncedLyrics: "[00:01.00] раз два", lyricsfile: file)
        let lines = Lyrics.Record(duration: 100, syncedLyrics: "[00:01.00] раз два")
        XCTAssertEqual(Lyrics.best([lines, words], duration: 100)?.rank, 3)
        XCTAssertEqual(Lyrics.best([lines], duration: 100)?.rank, 2)
    }

    func testOtherVersionGivesOnlyPlainText() {
        let records = [Lyrics.Record(duration: 300, plainLyrics: "слова", syncedLyrics: "[00:01.00] слова")]
        XCTAssertNil(Lyrics.best(records, duration: 200))
        XCTAssertEqual(Lyrics.anyPlain(records), .plain(["слова"]))
    }

    func testDropsForeignHeaderFromPlainText() {
        XCTAssertEqual(Lyrics.plainText("Paroles de la chanson X par Y\r\nраз"), .plain(["раз"]))
    }

    func testTitleWithoutNotes() {
        XCTAssertEqual(Lyrics.cleanTitle("Team (Young Bombs Remix)"), "Team")
        XCTAssertEqual(Lyrics.cleanTitle("One Kiss feat. Someone"), "One Kiss")
        XCTAssertEqual(Lyrics.cleanTitle("Song - 2011 Remaster"), "Song")
        XCTAssertEqual(Lyrics.cleanTitle("(I Can't Get No) Satisfaction"), "(I Can't Get No) Satisfaction")
        XCTAssertEqual(Lyrics.cleanTitle("Alive"), "Alive")
    }

    func testWordLightsUpOverItsOwnTime() {
        XCTAssertEqual(Lyrics.wordProgress(start: 1, next: 1.4, at: 0.9), 0)
        XCTAssertEqual(Lyrics.wordProgress(start: 1, next: 1.2, at: 1.1), 0.5, accuracy: 0.001)
        XCTAssertEqual(Lyrics.wordProgress(start: 1, next: 9, at: 1.3), 1, accuracy: 0.001)
        XCTAssertGreaterThan(Lyrics.lead, 0.3, "к моменту, когда слово звучит, оно уже горит целиком")
    }

    func testRejectedTextIsSkippedInAnyRecordAndService() {
        let wrong = Lyrics.Record(duration: 100, syncedLyrics: "[00:01.00] Чужие, слова!")
        let right = Lyrics.Record(duration: 100, syncedLyrics: "[00:01.00] свои слова")
        let rejected: Set<String> = [Lyrics.make(wrong)!.fingerprint!]
        XCTAssertEqual(Lyrics.best([wrong, right], duration: 100, rejected: rejected), Lyrics.make(right))
        XCTAssertNil(Lyrics.best([wrong], duration: 100, rejected: rejected))
        XCTAssertEqual(Lyrics.plainText("чужие слова")?.isRejected(rejected), true, "тот же текст без знаков и времени")
    }

    func testAfterRejectionInstrumentalIsNotAnAnswer() {
        let records = [Lyrics.Record(duration: 100, instrumental: true)]
        XCTAssertEqual(Lyrics.best(records, duration: 100), .instrumental)
        XCTAssertNil(Lyrics.best(records, duration: 100, rejected: ["чужие"]))
    }

    func testFirstArtistOfAList() {
        XCTAssertEqual(Lyrics.firstArtist("Justice, The Weeknd, Gesaffelstein"), "Justice")
        XCTAssertEqual(Lyrics.firstArtist("Queen"), "Queen")
    }
}
