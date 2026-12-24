import Foundation

/// Текст песни из LRCLIB: разбор ответа службы и выбор подходящей записи.
public enum Lyrics: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// Секунды от начала трека.
        public var time: Double
        public var text: String
        public init(time: Double, text: String) { (self.time, self.text) = (time, text) }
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
        public init(duration: Double? = nil, instrumental: Bool? = nil, plainLyrics: String? = nil, syncedLyrics: String? = nil) {
            (self.duration, self.instrumental, self.plainLyrics, self.syncedLyrics) = (duration, instrumental, plainLyrics, syncedLyrics)
        }
    }

    /// Запись без единой строки — то же, что отсутствие записи.
    public static func make(_ record: Record) -> Lyrics? {
        if record.instrumental == true { return .instrumental }
        let lines = parse(record.syncedLyrics ?? "")
        if !lines.isEmpty { return .synced(lines) }
        let plain = (record.plainLyrics ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return plain.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ? .plain(plain) : nil
    }

    /// Из найденного поиском: длительность расходится не больше чем на 5 с (иначе это другая версия и время строк не сойдётся),
    /// записи со временем строк — вперёд.
    public static func best(_ records: [Record], duration: Double?) -> Lyrics? {
        let fitting = records.filter { record in
            guard let duration, let other = record.duration else { return true }
            return abs(duration - other) <= 5
        }
        let found = fitting.compactMap(make)
        return found.first { if case .synced = $0 { return true } else { return false } } ?? found.first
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

    /// Строка, которая звучит на этой секунде; nil — ещё вступление.
    public static func currentIndex(_ lines: [Line], at position: Double) -> Int? {
        lines.lastIndex { $0.time <= position }
    }

    /// Плееры пишут всех исполнителей через запятую, а служба знает песню по первому.
    public static func firstArtist(_ artist: String) -> String {
        artist.split(whereSeparator: { ",;&".contains($0) }).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? artist
    }
}
