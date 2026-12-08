import Foundation

/// Когда прячущийся Dock показывать и убирать.
public struct DockReveal: Sendable {
    public static let showDelay: Double = 0.12
    public static let hideDelay: Double = 0.35

    public private(set) var isShown = false
    /// Когда состояние сменится само, если мышь не двинется; nil — ждать нечего.
    public private(set) var deadline: Double?

    public init() {}

    /// `atEdge` — мышь у нижнего края экрана, `overDock` — над панелью, `isHeld` — открыто меню или что-то тащат из Dock.
    /// Возвращает true, если видимость изменилась.
    public mutating func update(atEdge: Bool, overDock: Bool, isHeld: Bool, now: Double) -> Bool {
        let wantsChange = isShown ? !(atEdge || overDock || isHeld) : atEdge
        guard wantsChange else { deadline = nil; return false }
        let due = deadline ?? now + (isShown ? Self.hideDelay : Self.showDelay)
        guard now >= due else { deadline = due; return false }
        isShown.toggle()
        deadline = nil
        return true
    }
}
