import Foundation

/// Расчёты вкладки «Mac»: по снимкам системных счётчиков — доли, скорости и программы, грузящие процессор.
public enum MacStats {
    public struct CPUTicks: Equatable, Sendable {
        public var busy: UInt32
        public var idle: UInt32
        public init(busy: UInt32, idle: UInt32) { (self.busy, self.idle) = (busy, idle) }
    }

    public struct Traffic: Equatable, Sendable {
        public var received: UInt32
        public var sent: UInt32
        public init(received: UInt32, sent: UInt32) { (self.received, self.sent) = (received, sent) }
    }

    public struct Rates: Equatable, Sendable {
        public var down: Double
        public var up: Double
    }

    public struct AppLoad: Equatable, Sendable {
        public var name: String
        /// Как в «Мониторинге системы»: 100 — одно занятое ядро.
        public var percent: Double
    }

    /// Доля занятого процессора между двумя снимками, 0…1. Счётчики 32-битные и переполняются.
    public static func cpuLoad(from: CPUTicks, to: CPUTicks) -> Double? {
        let busy = Double(to.busy &- from.busy), total = busy + Double(to.idle &- from.idle)
        return total > 0 ? busy / total : nil
    }

    /// Байт в секунду по физическим интерфейсам (`en…`): с туннелем VPN тот же трафик посчитался бы дважды.
    public static func rates(from: [String: Traffic], to: [String: Traffic], seconds: Double) -> Rates? {
        guard seconds > 0 else { return nil }
        var down = 0.0, up = 0.0
        for (name, now) in to where name.hasPrefix("en") {
            guard let before = from[name] else { continue }
            down += Double(now.received &- before.received)
            up += Double(now.sent &- before.sent)
        }
        return Rates(down: down / seconds, up: up / seconds)
    }

    /// Занятая память по формуле «Мониторинга системы»: память программ, зарезервированная и сжатая.
    public static func memoryUsed(internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64) -> UInt64 {
        (internalPages - min(purgeable, internalPages) + wired + compressed) * pageSize
    }

    /// Имя программы по пути процесса: внешний `.app` (помощники складываются в свою программу), иначе имя файла.
    public static func appName(path: String) -> String {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? path
    }

    /// Самые прожорливые программы по выводу `ps -A -o pcpu=,comm=`.
    public static func topApps(ps output: String, count: Int = 3) -> [AppLoad] {
        var loads: [String: Double] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.drop(while: { $0 == " " }).split(separator: " ", maxSplits: 1)
            // Разделитель дроби зависит от языка системы.
            guard fields.count == 2, let percent = Double(fields[0].replacingOccurrences(of: ",", with: ".")) else { continue }
            let name = appName(path: fields[1].trimmingCharacters(in: .whitespaces))
            if name != "ps" { loads[name, default: 0] += percent }
        }
        return loads.filter { $0.value >= 0.5 }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .prefix(count)
            .map { AppLoad(name: $0.key, percent: $0.value) }
    }

    public static func rateText(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= 1_000_000 { return decimal(bytesPerSecond / 1_000_000) + " МБ/с" }
        return "\(Int((bytesPerSecond / 1000).rounded())) КБ/с"
    }

    /// Память считается двоичными гигабайтами, как в «Мониторинге системы».
    public static func memoryText(used: UInt64, total: UInt64) -> String {
        "\(decimal(Double(used) / 1_073_741_824)) из \(total / 1_073_741_824) ГБ"
    }

    /// Диск — десятичными, как в Finder.
    public static func diskText(free: Int64) -> String { "свободно \(Int((Double(free) / 1_000_000_000).rounded())) ГБ" }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}
