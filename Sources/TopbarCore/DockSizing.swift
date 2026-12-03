import Foundation

/// Размер значка, при котором ряд влезает в экран.
public enum DockSizing {
    public static let smallest: Double = 24
    public static let separatorWidth: Double = 9
    /// Поля подложки слева и справа.
    public static let padding: Double = 10
    /// Музыка с обложкой, названием и кнопками шире значка во столько раз.
    public static let musicUnits: Double = 3.6
    /// Таймер с цифрами — тоже.
    public static let timerUnits: Double = 1.8
    /// Ближайшее событие: название и время.
    public static let eventsUnits: Double = 2.8
    /// Погода: значок, градусы и город.
    public static let weatherUnits: Double = 2

    public static func measure(_ tiles: [DockTile], spacing: Double, isMusicNarrow: Bool = false) -> (units: Double, fixed: Double) {
        var units = 0.0
        var fixed = Double(max(tiles.count - 1, 0)) * spacing + 2 * padding
        for tile in tiles {
            switch tile.kind {
            case .separator: fixed += separatorWidth
            case .item(.spacer): units += 0.5
            case .item(.music): units += isMusicNarrow ? 1 : musicUnits
            case .item(.timer): units += timerUnits
            case .item(.events): units += eventsUnits
            case .item(.weather): units += weatherUnits
            default: units += 1
            }
        }
        return (units, fixed)
    }

    /// `units` — сколько ширин значка занимает ряд, `fixed` — ширина, не зависящая от значка (промежутки, поля, черты).
    public static func iconSize(preferred: Double, units: Double, fixed: Double, available: Double) -> Double {
        guard units > 0 else { return preferred }
        let fitting = ((available - fixed) / units).rounded(.down)
        return max(smallest, min(preferred, fitting))
    }
}
