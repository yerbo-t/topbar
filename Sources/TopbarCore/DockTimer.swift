import Foundation

/// Таймер обратного отсчёта на своём Dock. Время — настенное, в секундах: сон Mac тоже считается.
public struct DockTimer: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case running(end: Double)
        case paused(left: Double)
        case finished
    }

    public private(set) var state = State.idle
    public private(set) var duration: Double = 0

    public init() {}

    public mutating func start(seconds: Double, now: Double) {
        duration = seconds
        state = .running(end: now + seconds)
    }

    public mutating func pause(now: Double) {
        if case .running = state { state = .paused(left: remaining(now: now)) }
    }

    public mutating func resume(now: Double) {
        if case .paused(let left) = state { state = .running(end: now + left) }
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
        case .idle, .finished: 0
        case .running(let end): max(0, end - now)
        case .paused(let left): left
        }
    }

    /// Доля прошедшего, 0…1.
    public func progress(now: Double) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(now: now) / duration))
    }

    /// «05:00», «1:02:05»; неполная секунда считается целой.
    public static func text(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.up))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%02d:%02d", minutes, rest)
    }
}
