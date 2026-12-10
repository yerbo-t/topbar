import Foundation

/// Когда владелец последний раз прервал Claude (Esc, «No» в диалоге разрешения) — по журналу сессии (`transcript_path`).
/// События хука об этом нет, но Claude Code сразу дописывает в журнал отдельную реплику `[Request interrupted by user…]`.
///
/// Из журнала разбираются только эти строки, остальное содержимое никуда не уходит.
public enum InterruptReader {
    /// Прерывание ищут сразу после него, поэтому хвоста хватает: дальше в журнал до следующей реплики почти ничего не пишется.
    static let tailLimit: UInt64 = 256 << 10

    private static let texts: Set<String> = ["[Request interrupted by user]", "[Request interrupted by user for tool use]"]
    private static let marker = Data("[Request interrupted by user".utf8)

    public static func lastInterrupt(at path: String) -> Date? {
        guard path.hasSuffix(".jsonl"), let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(),
              (try? handle.seek(toOffset: size > tailLimit ? size - tailLimit : 0)) != nil,
              let data = try? handle.readToEnd() else { return nil }
        for line in data.split(separator: 0x0A).reversed() where line.range(of: marker) != nil {
            if let date = interruptDate(line) { return date }
        }
        return nil
    }

    /// Время реплики-прерывания. Те же слова внутри результата инструмента — прерван субагент, а сама сессия продолжает.
    private static func interruptDate(_ line: Data) -> Date? {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              row["type"] as? String == "user", row["isSidechain"] as? Bool != true,
              let message = row["message"] as? [String: Any],
              let blocks = message["content"] as? [[String: Any]],
              blocks.contains(where: { $0["type"] as? String == "text" && texts.contains($0["text"] as? String ?? "") }),
              let stamp = row["timestamp"] as? String else { return nil }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: stamp)
    }
}
