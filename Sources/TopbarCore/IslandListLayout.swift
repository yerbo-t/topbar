import CoreGraphics

/// Размеры раскрытого списка: панель слева (плеер и закреплённые значки) и список сессий по проектам справа.
/// По ним рисуется вид и считается окно острова.
public struct IslandListLayout: Equatable, Sendable {
    public static let pad: CGFloat = 6
    public static let bottomPad: CGFloat = 8
    public static let sideWidth: CGFloat = 300
    public static let gap: CGFloat = 8
    public static let listWidth: CGFloat = 560
    public static let headerHeight: CGFloat = 36
    public static let largeRow: CGFloat = 54
    public static let compactRow: CGFloat = 36
    public static let groupGap: CGFloat = 4
    public static let sidePad: CGFloat = 14
    public static let playerHeight: CGFloat = 135
    public static let dividerHeight: CGFloat = 29
    public static let pinsHeader: CGFloat = 20
    public static let pinsHeaderGap: CGFloat = 8
    public static let tileHeight: CGFloat = 40
    public static let tileGap: CGFloat = 6
    public static let messageGap: CGFloat = 8
    public static let collapseRow: CGFloat = 34
    /// Лимиты Claude: верхняя строка списка; без списка — в панели, по строке на счётчик (в ряд два не влезают).
    public static let usageRow: CGFloat = 30
    public static let usageLine: CGFloat = 22
    public static let usageGap: CGFloat = 8
    /// Остров вместе с вырезом не выше этой доли экрана; дальше список сессий прокручивается.
    public static let screenShare: CGFloat = 0.6

    public var hasSide: Bool
    public var hasList: Bool
    public var width: CGFloat
    /// Высота панели под вырезом.
    public var height: CGFloat
    /// Высота содержимого списка (шапка и все проекты) и сколько из неё видно.
    public var listContent: CGFloat
    public var listViewport: CGFloat

    public var scrolls: Bool { listContent > listViewport }

    /// `usageMeters` — сколько счётчиков лимитов Claude показать (0–2).
    public static func make(groups: [ProjectGroup], hasPlayer: Bool, pinCount: Int, messageHeight: CGFloat = 0, usageMeters: Int = 0,
                            notchHeight: CGFloat, screenHeight: CGFloat) -> IslandListLayout {
        let hasList = !groups.isEmpty
        // Ни сессий, ни плеера, ни значков — включён режим «не спать»: панель остаётся ради кнопок, которыми его выключают.
        let hasSide = hasPlayer || pinCount > 0 || !hasList
        var list: CGFloat = 0
        if hasList {
            let rows = groups.flatMap(\.sessions).reduce(CGFloat(0)) { $0 + ($1.isLarge ? largeRow : compactRow) }
            list = (usageMeters > 0 ? usageRow : 0) + headerHeight + rows + CGFloat(groups.count - 1) * groupGap
        }
        var side: CGFloat = 0
        if hasSide {
            let pinRows = CGFloat((pinCount + 1) / 2)
            var pins: CGFloat = 0
            if pinCount > 0 {
                pins = pinsHeader + pinsHeaderGap + pinRows * tileHeight + (pinRows - 1) * tileGap
                if messageHeight > 0 { pins += messageGap + messageHeight }
            }
            side = 2 * sidePad + (hasPlayer ? playerHeight : 0) + (hasPlayer && pinCount > 0 ? dividerHeight : 0) + pins
                + (hasList ? 0 : collapseRow)
            if !hasList, usageMeters > 0 { side += CGFloat(usageMeters) * usageLine + usageGap }
        }
        let room = max(0, (screenHeight * screenShare).rounded(.down) - notchHeight - pad - bottomPad)
        let viewport = min(list, max(room, side))
        let width = pad + (hasSide ? sideWidth : 0) + (hasSide && hasList ? gap : 0) + (hasList ? listWidth : 0) + pad
        return IslandListLayout(hasSide: hasSide, hasList: hasList, width: width, height: pad + max(side, viewport) + bottomPad,
                                listContent: list, listViewport: viewport)
    }
}
