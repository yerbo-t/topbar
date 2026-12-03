import Foundation

/// Размер значка, при котором ряд влезает в экран.
public enum DockSizing {
    public static let smallest: Double = 24

    /// `units` — сколько ширин значка занимает ряд, `fixed` — ширина, не зависящая от значка (промежутки, поля, черты).
    public static func iconSize(preferred: Double, units: Double, fixed: Double, available: Double) -> Double {
        guard units > 0 else { return preferred }
        let fitting = ((available - fixed) / units).rounded(.down)
        return max(smallest, min(preferred, fitting))
    }
}
