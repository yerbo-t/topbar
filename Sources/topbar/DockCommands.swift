import Foundation
import TopbarCore

/// Команды своих виджетов: запускает по сроку и по просьбе, ответ держит для значков и страницы Dock.
@MainActor
final class DockCommands: ObservableObject {
    /// Ответы по номеру своего виджета.
    @Published private(set) var results: [String: TileState.CommandResult] = [:]
    var onChange: (() -> Void)?
    private var lastRun: [String: Double] = [:]

    /// Запустить те, чей срок подошёл. Вызывается с часами topbar и после записи ряда.
    func refresh(_ commands: [DockCommand], slack: Double = 15) {
        let now = Date().timeIntervalSince1970
        for command in commands where command.isDue(lastRun: lastRun[command.id], now: now, slack: slack) { run(command) }
    }

    /// Запустить сейчас. Пока прежний запуск идёт, новый не начинается.
    func run(_ command: DockCommand) {
        var result = results[command.id] ?? TileState.CommandResult()
        guard !result.isRunning else { return }
        lastRun[command.id] = Date().timeIntervalSince1970
        guard !command.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            results[command.id] = TileState.CommandResult(failure: "Команда не задана")
            onChange?()
            return
        }
        result.isRunning = true
        results[command.id] = result
        onChange?()
        let text = command.command
        Task {
            let finished = await Self.execute(text)
            var result = results[command.id] ?? TileState.CommandResult()
            result.isRunning = false
            if let failure = CommandOutput.failure(status: finished.status, isTimedOut: finished.isTimedOut, errors: finished.errors) {
                result.failure = failure
            } else {
                result = TileState.CommandResult(lines: CommandOutput.lines(finished.output), time: Date().timeIntervalSince1970)
            }
            results[command.id] = result
            onChange?()
        }
    }

    /// Команда стала другой: прежний ответ к ней не относится.
    func forget(_ id: String) {
        guard results[id]?.isRunning != true else { return }
        results[id] = nil
        lastRun[id] = nil
    }

    private struct Finished: Sendable {
        var status: Int32
        var output: String
        var errors: String
        var isTimedOut: Bool
    }

    /// Ответ читается, пока не закроются оба вывода и не выйдет сама оболочка. Не вышла за предел — её останавливают;
    /// внук, держащий вывод открытым, ответа не задерживает: после остановки ждём ещё секунду и берём, что есть.
    private nonisolated static func execute(_ command: String) async -> Finished {
        await withCheckedContinuation { done in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            process.standardInput = FileHandle.nullDevice
            let output = Pipe(), errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            let run = Collected(done)
            for (pipe, isError) in [(output, false), (errors, true)] {
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty { handle.readabilityHandler = nil }
                    run.take(data, isError: isError)
                }
            }
            process.terminationHandler = { run.exited($0.terminationStatus) }
            do { try process.run() } catch {
                output.fileHandleForReading.readabilityHandler = nil
                errors.fileHandleForReading.readabilityHandler = nil
                return run.fail(error.localizedDescription)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(CommandOutput.timeLimit)) {
                // Оболочка вышла, а вывод держит запущенный ею в фоне процесс: берём, что есть.
                guard process.isRunning else { return run.finishNow() }
                run.timedOut()
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    run.finishNow()
                }
            }
        }
    }

    /// Собирает вывод из двух потоков и отдаёт ответ ровно один раз.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var output = Data(), errors = Data()
        private var openPipes = 2
        private var status: Int32?
        private var isTimedOut = false
        private var done: CheckedContinuation<Finished, Never>?

        init(_ done: CheckedContinuation<Finished, Never>) { self.done = done }

        func take(_ data: Data, isError: Bool) {
            lock.withLock {
                if data.isEmpty { openPipes -= 1 } else if isError {
                    if errors.count < CommandOutput.byteLimit { errors.append(data.prefix(CommandOutput.byteLimit - errors.count)) }
                } else if output.count < CommandOutput.byteLimit {
                    output.append(data.prefix(CommandOutput.byteLimit - output.count))
                }
            }
            finishIfReady()
        }

        func exited(_ code: Int32) {
            lock.withLock { status = code }
            finishIfReady()
        }

        func timedOut() { lock.withLock { isTimedOut = true } }

        func fail(_ reason: String) { finish(Finished(status: -1, output: "", errors: reason, isTimedOut: false)) }

        func finishNow() {
            let finished = lock.withLock { Finished(status: status ?? -1, output: text(output), errors: text(errors), isTimedOut: isTimedOut) }
            finish(finished)
        }

        private func finishIfReady() {
            let finished: Finished? = lock.withLock {
                guard let status, openPipes == 0 else { return nil }
                return Finished(status: status, output: text(output), errors: text(errors), isTimedOut: isTimedOut)
            }
            if let finished { finish(finished) }
        }

        private func finish(_ finished: Finished) {
            let done = lock.withLock { () -> CheckedContinuation<Finished, Never>? in
                defer { self.done = nil }
                return self.done
            }
            done?.resume(returning: finished)
        }

        private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
    }
}
