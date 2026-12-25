import Foundation

/// Текст песни из LRCLIB и lyrics.ovh: разбор ответов и выбор подходящей записи.
public enum Lyrics: Equatable, Sendable {
    public struct Word: Equatable, Sendable {
        public var time: Double
        /// Вместе с пробелом после слова: строка — это склейка слов.
        public var text: String
        public init(time: Double, text: String) { (self.time, self.text) = (time, text) }
    }

    public struct Line: Equatable, Sendable {
        /// Секунды от начала трека.
        public var time: Double
        public var text: String
        /// Время каждого слова; пусто — известно только начало строки.
        public var words: [Word]
        public init(time: Double, text: String, words: [Word] = []) { (self.time, self.text, self.words) = (time, text, words) }
    }

    /// Строки со временем: текущая подсвечивается.
    case synced([Line])
    case plain([String])
    case instrumental

    public struct Record: Decodable, Equatable, Sendable {
        public var duration: Double?
        public var instrumental: Bool?
        public var plainLyrics: String?
        public var syncedLyrics: String?
        public var lyricsfile: String?
        public init(duration: Double? = nil, instrumental: Bool? = nil, plainLyrics: String? = nil, syncedLyrics: String? = nil,
                    lyricsfile: String? = nil) {
            (self.duration, self.instrumental, self.plainLyrics, self.syncedLyrics, self.lyricsfile)
                = (duration, instrumental, plainLyrics, syncedLyrics, lyricsfile)
        }
    }

    /// Чем больше, тем лучше: слова со временем, строки со временем, просто текст.
    public var rank: Int {
        switch self {
        case .synced(let lines): return lines.contains { !$0.words.isEmpty } ? 3 : 2
        case .plain: return 1
        case .instrumental: return 0
        }
    }

    /// Отпечаток слов: у одной песни из разных служб и записей он один, несмотря на знаки и переносы. nil — слов нет.
    public var fingerprint: String? {
        let text: String
        switch self {
        case .synced(let lines): text = lines.map(\.text).joined()
        case .plain(let lines): text = lines.joined()
        case .instrumental: return nil
        }
        return String(text.lowercased().filter(\.isLetter).prefix(80))
    }

    /// Владелец отметил такой текст как чужой.
    /// После «не тот» и «без слов» не ответ: иначе оно перекрыло бы другие тексты, а вернуть прежний было бы нечем.
    public func isRejected(_ rejected: Set<String>) -> Bool { !rejected.isEmpty && (fingerprint.map(rejected.contains) ?? true) }

    /// Запись без единой строки — то же, что отсутствие записи.
    public static func make(_ record: Record) -> Lyrics? {
        if record.instrumental == true { return .instrumental }
        let timed = parseWords(record.lyricsfile ?? "")
        if timed.contains(where: { !$0.words.isEmpty }) { return .synced(timed) }
        let lines = parse(record.syncedLyrics ?? "")
        if !lines.isEmpty { return .synced(lines) }
        return plainText(record.plainLyrics ?? "")
    }

    public static func plainText(_ text: String) -> Lyrics? {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        // lyrics.ovh начинает иные тексты своим заголовком.
        if lines.first?.hasPrefix("Paroles de la chanson") == true { lines.removeFirst() }
        return lines.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ? .plain(lines) : nil
    }

    /// Из найденного поиском: длительность расходится не больше чем на 5 с (иначе это другая версия и время строк не сойдётся),
    /// лучшие по `rank` — вперёд.
    public static func best(_ records: [Record], duration: Double?, rejected: Set<String> = []) -> Lyrics? {
        let fitting = records.filter { record in
            guard let duration, let other = record.duration else { return true }
            return abs(duration - other) <= 5
        }
        var best: Lyrics?
        for found in fitting.compactMap(make) where !found.isRejected(rejected) && found.rank > (best?.rank ?? -1) { best = found }
        return best
    }

    /// Текст без времени из любой версии песни: для ремикса слова те же, а время строк — нет.
    public static func anyPlain(_ records: [Record], rejected: Set<String> = []) -> Lyrics? {
        records.lazy.compactMap { plainText($0.plainLyrics ?? "") }.first { !$0.isRejected(rejected) }
    }

    /// Разбор LRC: `[мм:сс.дд] строка`; на строке может стоять несколько времён, служебные метки пропускаются.
    public static func parse(_ lrc: String) -> [Line] {
        var lines: [Line] = []
        // «\r\n» для Swift один знак: делить по «\n» нельзя.
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let end = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<end].split(separator: ":")
                // Текст чужой: без границ огромное число минут роняло бы приложение.
                guard parts.count == 2, let minutes = Int(parts[0]), (0..<1000).contains(minutes),
                      let seconds = Double(parts[1]), (0..<60).contains(seconds) else { break }
                times.append(Double(minutes * 60) + seconds)
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// Разбор `lines:` из Lyricsfile (YAML службы LRCLIB): берётся только то, что она пишет, — строки, слова и их начало.
    public static func parseWords(_ file: String) -> [Line] {
        var lines: [Line] = []
        var isInLines = false, isWord = false
        for raw in file.split(whereSeparator: \.isNewline).prefix(20_000) {
            if raw == "lines:" { isInLines = true; continue }
            guard isInLines else { continue }
            // Следующий раздел без отступа — строки кончились.
            if !raw.hasPrefix(" "), !raw.hasPrefix("-") { break }
            let indent = raw.prefix { $0 == " " || $0 == "-" }.count
            let entry = raw.dropFirst(indent)
            guard let colon = entry.firstIndex(of: ":") else { continue }
            let key = entry[..<colon], value = scalar(entry[entry.index(after: colon)...])
            switch (key, raw.dropFirst(indent - min(indent, 2)).hasPrefix("- ")) {
            case ("text", true):
                isWord = indent > 2
                if !isWord { lines.append(Line(time: -1, text: value.trimmingCharacters(in: .whitespaces))) }
                else if !lines.isEmpty { lines[lines.count - 1].words.append(Word(time: -1, text: value)) }
            case ("start_ms", false):
                guard let ms = Int(value.trimmingCharacters(in: .whitespaces)), (0..<60_000_000).contains(ms), !lines.isEmpty else { continue }
                let time = Double(ms) / 1000
                if !isWord { lines[lines.count - 1].time = time }
                else if let last = lines[lines.count - 1].words.indices.last { lines[lines.count - 1].words[last].time = time }
            case ("words", false):
                isWord = true
            default:
                continue
            }
        }
        return lines.filter { $0.time >= 0 }.map { line in
            var line = line
            // Слова, которые не складываются в строку, подсвечивать нечем: строка остаётся целой.
            let joined = line.words.map(\.text).joined().filter { !$0.isWhitespace }
            // Без пробелов между словами на экране вышла бы склейка.
            let isGlued = line.words.map(\.text).joined().trimmingCharacters(in: .whitespaces) != line.text
            if line.words.contains(where: { $0.time < 0 }) || joined != line.text.filter({ !$0.isWhitespace }) || isGlued { line.words = [] }
            return line
        }.sorted { $0.time < $1.time }
    }

    private static func scalar(_ raw: Substring) -> String {
        let value = raw.drop { $0 == " " }
        guard value.count >= 2, let first = value.first, first == value.last, first == "'" || first == "\"" else { return String(value) }
        let inner = String(value.dropFirst().dropLast())
        if first == "'" { return inner.replacingOccurrences(of: "''", with: "'") }
        return (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? inner
    }

    /// На сколько подсветка идёт впереди голоса: по караоке читают, чтобы подпевать, и слово должно загореться раньше, чем
    /// прозвучит.
    public static let lead = 0.45

    /// Насколько слово уже «загорелось», 0…1: плавно от своего начала, не дольше 0,3 с.
    public static func wordProgress(start: Double, next: Double?, at position: Double) -> Double {
        let length = min(max((next ?? start + 0.3) - start, 0.12), 0.3)
        return min(max((position - start) / length, 0), 1)
    }

    /// Строка, которая звучит на этой секунде; nil — ещё вступление.
    public static func currentIndex(_ lines: [Line], at position: Double) -> Int? {
        lines.lastIndex { $0.time <= position }
    }

    /// Плееры пишут всех исполнителей через запятую, а служба знает песню по первому.
    public static func firstArtist(_ artist: String) -> String {
        artist.split(whereSeparator: { ",;&".contains($0) }).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? artist
    }

    /// Название без приписок, из-за которых служба не находит песню: «(Remix)», «[Remastered]», «feat. …».
    public static func cleanTitle(_ title: String) -> String {
        let notes = "feat|ft\\.|remix|remaster|radio edit|version|edit\\b|live|prod\\.|bonus"
        let cleaned = title
            .replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*(\(notes))[^\\)\\]]*[\\)\\]]", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+(feat\\.|ft\\.)\\s.*$", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+-\\s+[^-]*(remaster|radio edit|version)[^-]*$", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? title : cleaned
    }
}
