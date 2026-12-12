import Foundation

/// Ответ команды своего виджета: что из него попадает на значок и в окошко.
public enum CommandOutput {
    /// Больше ответа topbar не читает: значку нужна строка-другая, окошку — не больше `lineLimit` строк.
    public static let byteLimit = 4096
    public static let lineLimit = 20
    /// Дольше команда не идёт: её останавливают и показывают ошибку.
    public static let timeLimit = 20
    private static let lineWidth = 200
    private static let mainWidth = 14
    private static let noteWidth = 20

    /// Строки ответа без цветовых кодов терминала, пустых краёв и хвостовых пробелов.
    public static func lines(_ text: String) -> [String] {
        let clean = text.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        var lines = clean.components(separatedBy: .newlines).map { line in
            let trimmed = String(line.reversed().drop { $0.isWhitespace }.reversed())
            return trimmed.count > lineWidth ? String(trimmed.prefix(lineWidth - 1)) + "…" : trimmed
        }
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return Array(lines.prefix(lineLimit))
    }

    /// На значок: первая непустая строка крупно, вторая мелко. Длинное обрезается — значок ещё и ужимает шрифт.
    public static func face(_ lines: [String]) -> (main: String, note: String?) {
        let filled = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = filled.first else { return ("—", nil) }
        return (cut(first, mainWidth), filled.dropFirst().first.map { cut($0, noteWidth) })
    }

    /// Почему запуск не удался; nil — удался. Первая строка ошибок понятнее кода выхода.
    public static func failure(status: Int32, isTimedOut: Bool, errors: String) -> String? {
        if isTimedOut { return "дольше \(timeLimit) с — остановлена" }
        guard status != 0 else { return nil }
        return lines(errors).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "код выхода \(status)"
    }

    /// Многоточие не встаёт после запятой или пробела: «120 мс,…» читается хуже «120 мс…».
    private static func cut(_ text: String, _ width: Int) -> String {
        guard text.count > width else { return text }
        var head = text.prefix(width - 1)
        while let last = head.last, last.isWhitespace || ",;:".contains(last) { head.removeLast() }
        return head + "…"
    }
}
