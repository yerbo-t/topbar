import Foundation

/// Таймер и секундомер на своём Dock и на значке в системном. Время — настенное, в секундах: сон Mac тоже считается.
public struct DockTimer: Codable, Equatable, Sendable {
    public enum State: Codable, Equatable, Sendable {
        case idle
        case running(end: Double)
        case paused(left: Double)
        case finished
        /// Секундомер: `start` — когда пошёл бы отсчёт без пауз.
        case counting(start: Double)
        case countPaused(elapsed: Double)
    }

    public private(set) var state = State.idle
    public private(set) var duration: Double = 0

    public init() {}

    public mutating func start(seconds: Double, now: Double) {
        duration = seconds
        state = .running(end: now + seconds)
    }

    public mutating func startStopwatch(now: Double) {
        duration = 0
        state = .counting(start: now)
    }

    public mutating func pause(now: Double) {
        switch state {
        case .running: state = .paused(left: remaining(now: now))
        case .counting(let start): state = .countPaused(elapsed: max(0, now - start))
        default: break
        }
    }

    public mutating func resume(now: Double) {
        switch state {
        case .paused(let left): state = .running(end: now + left)
        case .countPaused(let elapsed): state = .counting(start: now - elapsed)
        default: break
        }
    }

    public var isPaused: Bool {
        switch state {
        case .paused, .countPaused: true
        default: false
        }
    }

    public mutating func reset() { self = DockTimer() }

    /// true — время вышло именно сейчас: сигнал подаётся один раз.
    public mutating func tick(now: Double) -> Bool {
        guard case .running(let end) = state, now >= end else { return false }
        state = .finished
        return true
    }

    public func remaining(now: Double) -> Double {
        switch state {
        case .idle, .finished, .counting, .countPaused: 0
        case .running(let end): max(0, end - now)
        case .paused(let left): left
        }
    }

    /// Доля прошедшего, 0…1.
    public func progress(now: Double) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(now: now) / duration))
    }

    /// Что написано на плитке: у таймера — сколько осталось, у секундомера — сколько прошло (только целые секунды).
    public func text(now: Double) -> String {
        switch state {
        case .counting(let start): Self.text(max(0, now - start).rounded(.down))
        case .countPaused(let elapsed): Self.text(elapsed.rounded(.down))
        default: Self.text(remaining(now: now))
        }
    }

    /// «05:00», «1:02:05»; неполная секунда считается целой.
    public static func text(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.up))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%02d:%02d", minutes, rest)
    }
}
