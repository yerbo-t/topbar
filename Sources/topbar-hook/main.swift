import Foundation
import TopbarCore

// Мост хука: Claude Code запускает его на каждое событие. Любая неудача — тихий выход с кодом 0.
let input = FileHandle.standardInput.readDataToEndOfFile()
// Режим строки статуса: запомнить лимиты Claude и отдать вход дальше без изменений — прежней команде.
if CommandLine.arguments.dropFirst().first == "statusline" {
    signal(SIGPIPE, SIG_IGN)
    if let usage = ClaudeUsage(statusInput: input) { ClaudeUsage.store(usage, at: Paths.usagePath) }
    try? FileHandle.standardOutput.write(contentsOf: input)
    exit(0)
}
if let output = BridgeRunner.run(
    stdin: input,
    environment: ProcessInfo.processInfo.environment,
    parentPid: getppid(),
    socketPath: Paths.socketPath
) {
    FileHandle.standardOutput.write(output)
}
exit(0)
