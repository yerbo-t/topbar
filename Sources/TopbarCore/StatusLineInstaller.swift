import Foundation

/// Подключает остров к строке статуса Claude Code, не заменяя её: мост снимает копию входа и передаёт его дальше
/// прежней команде. Без моста (приложение удалено) вход идёт напрямую, и строка статуса работает как раньше.
public enum StatusLineInstaller {
    private static let head = "if [ -x "
    private static let opening = " statusline; else cat; fi | ("
    private static let closing = "\n) # topbar-statusline"
    /// Команда на случай, когда строки статуса не было: ничего не печатает, при удалении убирается целиком.
    private static let silent = "cat >/dev/null"

    public static func install(into data: Data?, bridgePath: String) throws -> Data {
        var root = try HookInstaller.parse(data)
        var line = try statusLine(root) ?? [:]
        let current = line["command"] as? String
        let original = current.flatMap(unwrapped) ?? current ?? silent
        let quoted = "'" + bridgePath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        line["type"] = "command"
        line["command"] = "\(head)\(quoted) ]; then \(quoted)\(opening)\(original)\(closing)"
        root["statusLine"] = line
        return try HookInstaller.serialize(root)
    }

    public static func remove(from data: Data) throws -> Data {
        var root = try HookInstaller.parse(data)
        if var line = try statusLine(root), let original = (line["command"] as? String).flatMap(unwrapped) {
            line["command"] = original
            root["statusLine"] = original == silent ? nil : line
        }
        return try HookInstaller.serialize(root)
    }

    public static func isInstalled(in data: Data?) -> Bool {
        guard let root = try? HookInstaller.parse(data), let command = (root["statusLine"] as? [String: Any])?["command"] as? String
        else { return false }
        return unwrapped(command) != nil
    }

    private static func statusLine(_ root: [String: Any]) throws -> [String: Any]? {
        guard let value = root["statusLine"] else { return nil }
        guard let line = value as? [String: Any] else { throw HookInstaller.InstallError.unexpectedShape("statusLine") }
        return line
    }

    /// Прежняя команда из обёртки; nil — команда не наша.
    private static func unwrapped(_ command: String) -> String? {
        guard command.hasPrefix(head), command.hasSuffix(closing), let start = command.range(of: opening) else { return nil }
        return String(command[start.upperBound...].dropLast(closing.count))
    }
}
