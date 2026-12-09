import CoreGraphics

/// Перенос длинной строки команды на карточке. Строки экрана считаем сами, а не отдаём перенос тексту SwiftUI: так известно,
/// где настоящая строка команды, а где её перенесённый хвост, и высота ящика получается точной, без оценки.
public enum LineWrap {
    /// Строки экрана для одной строки текста: разрыв после пробелов, слово длиннее строки режется по знакам.
    /// Склейка результата даёт исходную строку. `measure` — ширина текста (в приложении — по шрифту).
    public static func rows(_ line: String, width: CGFloat, measure: (String) -> CGFloat) -> [String] {
        if measure(line) <= width { return [line] }
        var rows: [String] = []
        var current = ""
        for chunk in chunks(line) {
            // Пробелы на месте разрыва в ширину не идут: из-за них слово не должно уезжать на следующую строку.
            if measure(current + withoutTrailingSpaces(chunk)) <= width {
                current += chunk
                continue
            }
            if !current.isEmpty { rows.append(current) }
            var rest = chunk
            while measure(String(withoutTrailingSpaces(rest))) > width {
                let count = fittingPrefix(rest, width: width, measure: measure)
                rows.append(String(rest.prefix(count)))
                rest = rest.dropFirst(count)
            }
            current = String(rest)
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    private static func isSpace(_ character: Character) -> Bool { character == " " || character == "\t" }

    /// Куски «слово и пробелы за ним»: разрывать строку можно только между ними.
    private static func chunks(_ line: String) -> [Substring] {
        var result: [Substring] = []
        var start = line.startIndex
        var isAfterSpace = false
        for index in line.indices {
            let space = isSpace(line[index])
            if isAfterSpace, !space {
                result.append(line[start..<index])
                start = index
            }
            isAfterSpace = space
        }
        result.append(line[start...])
        return result
    }

    private static func withoutTrailingSpaces(_ text: Substring) -> Substring {
        var end = text.endIndex
        while end > text.startIndex, isSpace(text[text.index(before: end)]) { end = text.index(before: end) }
        return text[..<end]
    }

    /// Сколько знаков с начала помещается в ширину (не меньше одного, иначе перенос не сдвинется с места).
    private static func fittingPrefix(_ text: Substring, width: CGFloat, measure: (String) -> CGFloat) -> Int {
        var low = 1, high = text.count
        while low < high {
            let middle = (low + high + 1) / 2
            if measure(String(text.prefix(middle))) <= width { low = middle } else { high = middle - 1 }
        }
        return low
    }
}
