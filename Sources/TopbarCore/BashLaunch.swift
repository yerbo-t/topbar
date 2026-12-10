import Foundation

/// Узнать по таблице процессов, что Claude Code уже запустил команду Bash, о которой спрашивал разрешение.
/// Нужно потому, что «Да» в диалоге самого Claude Code событий не шлёт: хук запроса продолжает ждать, а следующее событие
/// (`PostToolUse`) приходит, только когда команда закончится, — у долгой команды через минуты.
public enum BashLaunch {
    /// Командная строка оболочки (аргументы через пробел) запускает именно `command`. Claude Code 2.1 запускает команду
    /// как `zsh -c … eval '<команда>' && pwd -P …`, заменяя в ней каждую `'` на `'"'"'`. Другая обёртка — просто «не узнали»:
    /// тогда карточку, как и прежде, закроет `PostToolUse`.
    public static func isRunning(_ command: String, commandLine: String) -> Bool {
        guard !command.isEmpty else { return false }
        let quoted = command.replacingOccurrences(of: "'", with: "'\"'\"'")
        return commandLine.contains("eval '\(quoted)'")
    }

    /// Командная строка — оболочка, в которой Claude Code выполняет какую-то команду Bash. Остальные дети его процесса
    /// (caffeinate, серверы MCP) живут всю сессию и о том, идёт ли команда, ничего не говорят.
    public static func isToolShell(_ commandLine: String) -> Bool {
        commandLine.contains("eval '") || commandLine.contains("/shell-snapshots/")
    }
}
