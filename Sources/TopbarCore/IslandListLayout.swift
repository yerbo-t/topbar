import CoreGraphics

/// Размеры раскрытого списка: панель слева (плеер, лимиты Claude и вкладки) и список сессий по проектам справа.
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
    public static let pinsHeader: CGFloat = 20
    public static let pinsHeaderGap: CGFloat = 8
    public static let tileHeight: CGFloat = 40
    public static let tileGap: CGFloat = 6
    /// Черта между плеером и лимитами Claude под ним.
    public static let limitsRule: CGFloat = 17
    /// Переключатель вкладок вместе с отступами над и под ним.
    public static let tabsHeight: CGFloat = 44
    /// Сколько места под вкладку просит панель: одно на все вкладки, чтобы переключение не меняло размер острова.
    public static let tabSlot: CGFloat = 270
    public static let messageGap: CGFloat = 8
    public static let collapseRow: CGFloat = 34
    /// Лимиты Claude: верхняя строка списка; без списка — в панели, по строке на счётчик (в ряд два не влезают).
    public static let usageRow: CGFloat = 30
    public static let usageLine: CGFloat = 22
    public static let usageGap: CGFloat = 8
    /// Остров вместе с вырезом не выше этой доли экрана; дальше список сессий прокручивается.
    public static let screenShare: CGFloat = 0.6

    public var hasList: Bool
    public var width: CGFloat
    /// Высота панели под вырезом.
    public var height: CGFloat
    /// Высота содержимого списка (шапка и все проекты) и сколько из неё видно.
    public var listContent: CGFloat
    public var listViewport: CGFloat
    /// Место под открытую вкладку; что не влезло, прокручивается внутри.
    public var tabHeight: CGFloat
    /// Лимиты Claude стоят в панели (под плеером или, без списка, сверху), а не строкой над списком.
    public var limitsInPanel: Bool

    public var scrolls: Bool { listContent > listViewport }

    /// `usageMeters` — сколько счётчиков лимитов Claude показать (0–2).
    public static func make(groups: [ProjectGroup], hasPlayer: Bool, usageMeters: Int = 0,
                            notchHeight: CGFloat, screenHeight: CGFloat) -> IslandListLayout {
        let hasList = !groups.isEmpty
        let limitsInPanel = usageMeters > 0 && (hasPlayer || !hasList)
        var list: CGFloat = 0
        if hasList {
            let rows = groups.flatMap(\.sessions).reduce(CGFloat(0)) { $0 + ($1.isLarge ? largeRow : compactRow) }
            list = (usageMeters > 0 && !limitsInPanel ? usageRow : 0) + headerHeight + rows + CGFloat(groups.count - 1) * groupGap
        }
        var fixed = 2 * sidePad + (hasPlayer ? playerHeight : 0) + tabsHeight + (hasList ? 0 : collapseRow)
        if limitsInPanel { fixed += (hasPlayer ? limitsRule : 0) + CGFloat(usageMeters) * usageLine + usageGap }
        let room = max(0, (screenHeight * screenShare).rounded(.down) - notchHeight - pad - bottomPad)
        let side = fixed + max(0, min(tabSlot, room - fixed))
        let viewport = min(list, max(room, side))
        let content = max(side, viewport)
        let width = pad + sideWidth + (hasList ? gap + listWidth : 0) + pad
        // Рядом с длинным списком панель выше, и вкладке достаётся всё, что осталось.
        return IslandListLayout(hasList: hasList, width: width, height: pad + content + bottomPad, listContent: list,
                                listViewport: viewport, tabHeight: max(0, content - fixed), limitsInPanel: limitsInPanel)
    }
}
