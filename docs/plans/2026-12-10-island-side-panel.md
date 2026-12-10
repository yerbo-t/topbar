# Раскрытый остров: панель сбоку, сессии по проектам — план реализации

> **Выполнен 2026-12-10** в ветке `feat/island-side-panel`. Отступления от плана: ветка ведётся от `origin/main`, а не от `feat/next` (та отстала на 84 коммита — без своего Dock и лимитов Claude); добавлена строка лимитов (в шапке столбца сессий, без сессий — в панели); задачи 5–7 легли несколькими коммитами; слежение за указателем по положению распространено на все виды острова и вынесено в ядро (`IslandHover`). Что проверено — в конце спеки.

> Исполнять по задачам, по порядку, в одной сессии; субагентов не запускать (правило владельца). Шаги — флажки `- [ ]`. После каждого зелёного шага — микро-коммит по путям (`git commit -- <пути>`), не `git add -A`: в папке работают параллельные сессии.

**Цель:** раскрытый список острова — панель 880 пт под вырезом: слева плеер и плитки закреплённых значков, справа сессии по проектам; строка меню не накрыта.

**Как устроено:** чистая логика (группы по проектам, сводка шапки, размеры панели и списка) — в `TopbarCore` с тестами. Оболочка получает у фигуры острова отступ сверху и радиус верхних углов; окно раскрытого списка занимает только панель под вырезом, поэтому меню и значки под ним не оказываются. «Указатель на острове» в раскрытом списке определяется по положению указателя, а не наведением на фигуру.

**Стек:** Swift 5.10 / SwiftPM, AppKit + SwiftUI, XCTest; macOS 14+.

**Спека:** `docs/specs/features/2026-12-10-island-side-panel.md` — все размеры и решения там.

---

## Файлы

| Файл | Что с ним |
|---|---|
| `Sources/TopbarCore/ProjectGroup.swift` | новый: `ProjectGroup`, `GroupedSession`, `ProjectGroup.make` |
| `Sources/TopbarCore/IslandListLayout.swift` | новый: размеры раскрытого списка |
| `Sources/TopbarCore/IslandPresenter.swift` | `listSummaryChips` |
| `Tests/TopbarCoreTests/ProjectGroupTests.swift`, `IslandListLayoutTests.swift` | новые |
| `Tests/TopbarCoreTests/IslandPresenterTests.swift` | тест сводки шапки |
| `Sources/topbar/IslandViewModel.swift` | `ShapeRect.y` / `topRadius`, группы и размеры списка, `onEditPins` |
| `Sources/topbar/IslandPanelController.swift` | окно под вырезом, переход с отступом, слежение за указателем |
| `Sources/topbar/IslandView.swift` | фигура с верхними углами; `ListView` заново; строки сессий |
| `Sources/topbar/SidePanelView.swift` | новый: подложка панели, плеер, значки, «Свернуть» без сессий |
| `Sources/topbar/PlayerView.swift` | плеер 135 пт вместо 164 |
| `Sources/topbar/PinnedRow.swift` → `PinTilesView.swift` | `git mv`; плитки вместо ряда; `PinnedRowMetrics`, `FlowRows`, `ListFooterInfo` уходят |
| `Sources/TopbarCore/FlowLines.swift`, `Tests/TopbarCoreTests/FlowLinesTests.swift` | удалить: считали строки ряда, больше никто не зовёт |
| `Sources/topbar/MenuController.swift`, `AppDelegate.swift` | `showIconSettings()` и связь с островом |
| `.claude/rules/island-list.md` (новый), `.claude/rules/menu-bar-icons.md` | правила — вместе с кодом |

---

## Задача 1. Проба: окно под вырезом и указатель на вырезе

Самое рискованное место — не раскладка, а поведение окна. Пробуем на нынешнем списке (440 пт, старое содержимое), ничего не перерисовывая: если проба не проходит, остальной план не меняется, меняется только способ из этой задачи.

**Файлы:** `Sources/topbar/IslandViewModel.swift`, `IslandPanelController.swift`, `IslandView.swift`.

- [ ] **Шаг 1.** `ShapeRect` получает отступ сверху и радиус верхних углов:

```swift
struct ShapeRect: Equatable {
    var x: CGFloat
    var y: CGFloat = 0
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat
    var topRadius: CGFloat = 0
}
```

- [ ] **Шаг 2.** В `IslandViewModel` рядом с `cornerRadius`:

```swift
    /// На сколько окно острова отступает от верха экрана: раскрытый список висит под вырезом и строку меню не накрывает.
    var topInset: CGFloat { presenter.mode == .list ? (geometry?.notchHeight ?? 32) : 0 }
    var topRadius: CGFloat { presenter.mode == .list ? 22 : 0 }
```

В `computeSize()` у `.list` убрать высоту выреза из высоты (окно начинается под ним): `notchH + 10 + …` → `10 + …`. В `ListView` убрать верхний `Spacer` на высоту выреза (оставить 6).

- [ ] **Шаг 3.** `IslandView.body`: фигура с верхними углами и сдвигом вниз.

```swift
        let outline = UnevenRoundedRectangle(topLeadingRadius: shape.topRadius, bottomLeadingRadius: shape.radius,
                                             bottomTrailingRadius: shape.radius, topTrailingRadius: shape.topRadius)
        …
        .offset(x: shape.x, y: shape.y)
        .onHover { if model.mode != .list { model.hover($0) } }
```

- [ ] **Шаг 4.** `IslandPanelController.layout()`: цель и переход с отступом.

```swift
        let top = screen.maxY - model.topInset
        let target = NSRect(x: screen.midX + model.centerShift - size.width / 2, y: top - size.height, width: size.width, height: size.height)
        let shapeTarget = ShapeRect(x: 0, width: size.width, height: size.height, radius: model.cornerRadius, topRadius: model.topRadius)
```

Первое появление: при `model.topInset > 0` начальная фигура — полоса шириной с вырез и высотой 0 у верха окна (панель вырастает из нижнего края выреза), иначе как сейчас. Переход между размерами:

```swift
        model.shape = ShapeRect(x: old.minX - union.minX + oldShape.x, y: union.maxY - old.maxY + oldShape.y, width: oldShape.width,
                                height: oldShape.height, radius: oldShape.radius, topRadius: oldShape.topRadius)
        panel.setFrame(union, display: true)
        let moved = ShapeRect(x: target.minX - union.minX, y: union.maxY - target.maxY, width: target.width, height: target.height,
                              radius: model.cornerRadius, topRadius: model.topRadius)
```

`hide()`: если окно стоит под вырезом (`panel.frame.maxY < screen.maxY - 1`), фигура сжимается к высоте 0 у верха окна, иначе в вырез, как сейчас.

- [ ] **Шаг 5.** Слежение за указателем в раскрытом списке. В `layout()` запоминать рамку свёрнутого острова (`stripFrame = target`, когда `model.mode == .collapsed`) и рамку списка (`listFrame = target`, когда `.list`); таймер живёт, только пока режим `.list`.

```swift
    /// Раскрытый список: «указатель на острове» — на панели или на полосе у выреза, где стоял свёрнутый остров. Наведение на
    /// фигуру тут не годится: на вырезе фигуры нет, и список закрывался бы под указателем, который с выреза не уходил.
    private var pointerTimer: Timer?
    private var isPointerInside: Bool?
    private var stripFrame = NSRect.zero
    private var listFrame = NSRect.zero

    private func watchPointer(_ on: Bool) {
        guard on != (pointerTimer != nil) else { return }
        pointerTimer?.invalidate()
        pointerTimer = nil
        isPointerInside = nil
        guard on else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let point = NSEvent.mouseLocation
                let inside = self.stripFrame.contains(point) || self.listFrame.contains(point)
                guard inside != self.isPointerInside else { return }
                self.isPointerInside = inside
                self.model.hover(inside)
            }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }
```

Звать `watchPointer(model.mode == .list)` в начале `layout()`. Если список открылся, а свёрнутого острова до этого не было (`stripFrame` пуст или с другого экрана) — полоса равна вырезу: `NSRect(x: screen.midX - notchWidth / 2, y: screen.maxY - notchHeight, width: notchWidth, height: notchHeight)`.

- [ ] **Шаг 6.** `swift build`. Пробный экземпляр (см. «Как проверять оболочку» внизу) с `--debug-fake-player` и двумя сессиями через мост пробной копии. Критерии — все три:
  1. Список раскрыт наведением, указатель пять секунд стоит на вырезе, потом на бывшем ухе → список открыт, не мигает (запись экрана, не снимок окна).
  2. Переход закончился → `winlist` показывает окно острова с верхом на `screen.maxY - notchHeight`: ни одно окно topbar не пересекает строку меню. Это и есть доказательство, что меню нажимаются; настоящий клик — только по своему окну-мишени, поставленному под строкой меню рядом с панелью (он должен дойти до мишени и свернуть список).
  3. Указатель уведён в сторону → список закрылся примерно через 0,7 с; свёрнутый остров на месте, уши целы.
  4. Список открыт кликом, клик по полосе у выреза → список свернулся и не раскрылся снова сам, пока указатель лежит на месте (свёрнутый остров появляется под указателем — проверить, что наведение без движения его не раскрывает; раскрывает — после клика по полосе не принимать наведение, пока указатель не сдвинулся).
- [ ] **Шаг 7.** Прошло — коммит `feat(island): the open list hangs under the notch — its window no longer covers the menu bar; the pointer on the notch keeps the list open`. Не прошёл критерий 1 — запасной путь: второе окно шириной с полосу у выреза, которое только сообщает наведение (`ignoresMouseEvents = false`, без содержимого); критерий 2 — искать, что оставило окно на строке меню (итоговая рамка, а не объединённая), способ не менять.

## Задача 2. Ядро: группы по проектам

**Файлы:** создать `Sources/TopbarCore/ProjectGroup.swift`, `Tests/TopbarCoreTests/ProjectGroupTests.swift`.

- [ ] **Шаг 1. Тесты.**

```swift
import XCTest
@testable import TopbarCore

final class ProjectGroupTests: XCTestCase {
    private func session(_ id: String, root: String, name: String? = nil, branch: String? = "main", _ status: SessionStatus = .idle,
                         seen: TimeInterval = 0, action: String = "", host: String? = "Ghostty") -> Session {
        Session(sessionId: id, projectRoot: root, project: (root as NSString).lastPathComponent, branch: branch, status: status,
                currentAction: action, pid: 1, processStartedAt: nil, hostApp: host, tty: nil, hints: [:], permissionMode: nil,
                firstSeenAt: Fx.t0.addingTimeInterval(seen), lastEventAt: Fx.t0, running: [], unseenDone: false, queue: [], name: name)
    }

    func testSessionsOfOneFolderShareAGroup() {
        let groups = ProjectGroup.make([session("a", root: "/w/api", name: "A"), session("b", root: "/w/web", name: "B"),
                                        session("c", root: "/w/api", name: "C")])
        XCTAssertEqual(groups.map(\.project), ["api", "web"])
        XCTAssertEqual(groups[0].sessions.map(\.id), ["a", "c"])
    }

    func testProjectWithMostUrgentSessionComesFirst() {
        let groups = ProjectGroup.make([session("a", root: "/w/api", .working), session("b", root: "/w/web", .idle),
                                        session("c", root: "/w/web", .waitingPermission), session("d", root: "/w/docs", .done)])
        XCTAssertEqual(groups.map(\.project), ["web", "docs", "api"])
    }

    func testSessionsInsideAProjectGoByUrgencyThenArrival() {
        let groups = ProjectGroup.make([session("old", root: "/w/api", .idle, seen: 0), session("new", root: "/w/api", .idle, seen: 5),
                                        session("hot", root: "/w/api", .waitingPermission, seen: 9)])
        XCTAssertEqual(groups[0].sessions.map(\.id), ["hot", "old", "new"])
    }

    func testNamedSessionShowsNameWithBranchBeside() {
        let row = ProjectGroup.make([session("a", root: "/w/api", name: "Импорт", branch: "feat/import")])[0].sessions[0]
        XCTAssertEqual(row.title, "Импорт")
        XCTAssertEqual(row.branch, "feat/import")
    }

    func testUnnamedSessionShowsBranchAsTitle() {
        let row = ProjectGroup.make([session("a", root: "/w/api", branch: "main")])[0].sessions[0]
        XCTAssertEqual(row.title, "main")
        XCTAssertNil(row.branch, "ветка уже стоит на месте имени")
    }

    func testUnnamedSessionWithoutBranchSaysSo() {
        XCTAssertEqual(ProjectGroup.make([session("a", root: "/w/api", branch: nil)])[0].sessions[0].title, "без имени")
    }

    func testSameTitleAndBranchAreNumberedByArrival() {
        let rows = ProjectGroup.make([session("late", root: "/w/api", seen: 5), session("early", root: "/w/api", seen: 0),
                                      session("other", root: "/w/api", branch: "dev", seen: 1)])[0].sessions
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.title) }), ["early": "main", "late": "main #2", "other": "dev"])
    }

    func testWaitingAndDoneRowsAreLarge() {
        let rows = ProjectGroup.make([session("w", root: "/w/a", .waitingPermission), session("d", root: "/w/b", .done),
                                      session("r", root: "/w/c", .working), session("i", root: "/w/d", .idle)]).flatMap(\.sessions)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.isLarge) }), ["w": true, "d": true, "r": false, "i": false])
    }

    func testDetailIsActionOrHostApp() {
        let rows = ProjectGroup.make([session("a", root: "/w/a", action: "Edit: x.ts"), session("b", root: "/w/b", host: "VS Code")]).flatMap(\.sessions)
        XCTAssertEqual(rows.map(\.detail), ["Edit: x.ts", "VS Code"])
    }

    func testSameNamedFoldersStaySeparate() {
        let groups = ProjectGroup.make([session("a", root: "/one/app"), session("b", root: "/two/app")])
        XCTAssertEqual(groups.map(\.root), ["/one/app", "/two/app"])
    }
}
```

- [ ] **Шаг 2.** `swift test --filter ProjectGroupTests` → не собирается: `ProjectGroup` не найден.
- [ ] **Шаг 3. Код.**

```swift
import Foundation

/// Сессия в строке раскрытого списка: что написать крупно и что рядом.
public struct GroupedSession: Equatable, Sendable, Identifiable {
    public var session: Session
    /// Имя сессии; без имени — ветка; без ветки — «без имени». Одинаковые в проекте различаются суффиксом « #2».
    public var title: String
    /// Ветка рядом с именем; nil, если ветка уже стоит на месте имени или её нет.
    public var branch: String?

    public var id: String { session.sessionId }
    /// Сессии нужен владелец (ждёт разрешения или ответа, готова): такая строка крупная, в две линии.
    public var isLarge: Bool { session.status == .waitingPermission || session.status == .done }
    /// Что сессия делает сейчас; если ничего — приложение, в котором она открыта.
    public var detail: String { session.currentAction.isEmpty ? (session.hostApp ?? "") : session.currentAction }
}

/// Сессии одной папки проекта в раскрытом списке острова.
public struct ProjectGroup: Equatable, Sendable, Identifiable {
    public var root: String
    public var project: String
    public var sessions: [GroupedSession]

    public var id: String { root }

    /// Проекты — по самой срочной своей сессии, при равенстве по имени; сессии внутри — по срочности, затем по времени появления.
    public static func make(_ sessions: [Session]) -> [ProjectGroup] {
        let groups = Dictionary(grouping: sessions, by: \.projectRoot).map { root, members -> ProjectGroup in
            let ordered = members.sorted {
                if $0.status.urgency != $1.status.urgency { return $0.status.urgency < $1.status.urgency }
                return ($0.firstSeenAt, $0.sessionId) < ($1.firstSeenAt, $1.sessionId)
            }
            return ProjectGroup(root: root, project: members[0].project, sessions: titled(ordered))
        }
        return groups.sorted {
            let a = $0.sessions[0].session.status.urgency, b = $1.sessions[0].session.status.urgency
            if a != b { return a < b }
            return ($0.project, $0.root) < ($1.project, $1.root)
        }
    }

    private static func titled(_ sessions: [Session]) -> [GroupedSession] {
        func base(_ s: Session) -> GroupedSession {
            if let name = s.name, !name.isEmpty { return GroupedSession(session: s, title: name, branch: s.branch) }
            return GroupedSession(session: s, title: s.branch ?? "без имени", branch: nil)
        }
        var seen: [[String]: Int] = [:]
        var number: [String: Int] = [:]
        for s in sessions.sorted(by: { ($0.firstSeenAt, $0.sessionId) < ($1.firstSeenAt, $1.sessionId) }) {
            let row = base(s)
            seen[[row.title, row.branch ?? ""], default: 0] += 1
            number[s.sessionId] = seen[[row.title, row.branch ?? ""]]
        }
        return sessions.map { s in
            var row = base(s)
            if let n = number[s.sessionId], n > 1 { row.title += " #\(n)" }
            return row
        }
    }
}
```

- [ ] **Шаг 4.** `swift test --filter ProjectGroupTests` → 10 тестов прошли.
- [ ] **Шаг 5.** Коммит `feat(core): sessions grouped by project folder — the project with the most urgent session first; an unnamed session shows its branch`.

## Задача 3. Ядро: сводка в шапке списка

**Файлы:** `Sources/TopbarCore/IslandPresenter.swift`, `Tests/TopbarCoreTests/IslandPresenterTests.swift`.

- [ ] **Шаг 1. Тест** (в `IslandPresenterTests`):

```swift
    func testListSummaryCountsIdleToo() {
        presenter.update(sessions: [session("a", .waitingPermission), session("b", .working), session("c", .working), session("d", .idle)])
        XCTAssertEqual(presenter.listSummaryChips.map(\.text), ["1 ждёт", "2 работает", "1 простаивает"])
        XCTAssertEqual(presenter.summaryChips.map(\.text), ["1 ждёт", "2 работает"], "в ушах простаивающие по-прежнему не показываются")
    }
```

- [ ] **Шаг 2.** `swift test --filter IslandPresenterTests` → не собирается.
- [ ] **Шаг 3. Код** (после `summaryChips`):

```swift
    /// Сводка в шапке раскрытого списка: те же слова, что в ушах, но простаивающие считаются всегда — она заменяет «N сессий».
    public var listSummaryChips: [SummaryChip] {
        var counts: [SessionStatus: Int] = [:]
        for s in sessions { counts[s.status, default: 0] += 1 }
        let words: [(SessionStatus, String)] = [(.waitingPermission, "ждёт"), (.done, "готово"), (.working, "работает"), (.idle, "простаивает")]
        return words.compactMap { status, word in counts[status].map { SummaryChip(status: status, count: $0, text: "\($0) \(word)") } }
    }
```

- [ ] **Шаг 4.** Тесты класса зелёные. Коммит `feat(core): list header summary counts idle sessions too`.

## Задача 4. Ядро: размеры раскрытого списка

**Файлы:** создать `Sources/TopbarCore/IslandListLayout.swift`, `Tests/TopbarCoreTests/IslandListLayoutTests.swift`.

- [ ] **Шаг 1. Тесты.**

```swift
import CoreGraphics
import XCTest
@testable import TopbarCore

final class IslandListLayoutTests: XCTestCase {
    /// `large` крупных строк и `compact` однострочных, по `perProject` сессий на проект.
    private func groups(large: Int, compact: Int, perProject: Int = 1) -> [ProjectGroup] {
        let statuses = Array(repeating: SessionStatus.waitingPermission, count: large) + Array(repeating: .idle, count: compact)
        let sessions = statuses.enumerated().map { index, status in
            Session(sessionId: "s\(index)", projectRoot: "/w/p\(index / perProject)", project: "p\(index / perProject)", branch: "main",
                    status: status, currentAction: "", pid: 1, processStartedAt: nil, hostApp: nil, tty: nil, hints: [:], permissionMode: nil,
                    firstSeenAt: Fx.t0, lastEventAt: Fx.t0, running: [], unseenDone: false, queue: [], name: "n\(index)")
        }
        return ProjectGroup.make(sessions)
    }

    private func layout(_ groups: [ProjectGroup], player: Bool = true, pins: Int = 6, message: CGFloat = 0) -> IslandListLayout {
        IslandListLayout.make(groups: groups, hasPlayer: player, pinCount: pins, messageHeight: message, notchHeight: 32, screenHeight: 982)
    }

    func testFullIslandIs880Wide() {
        // 3 крупные + 3 однострочные в шести проектах: 36 + 162 + 108 + 5 × 4 = 326; панель 28 + 135 + 29 + 160 = 352 выше.
        let result = layout(groups(large: 3, compact: 3))
        XCTAssertEqual(result.width, 880)
        XCTAssertEqual(result.height, 6 + 352 + 8)
        XCTAssertFalse(result.scrolls)
    }

    func testListTallerThanPanelSetsHeight() {
        // 3 крупные + 5 однострочных в восьми проектах: 36 + 162 + 180 + 7 × 4 = 406.
        XCTAssertEqual(layout(groups(large: 3, compact: 5)).height, 6 + 406 + 8)
    }

    func testSessionsOfOneProjectHaveNoGapBetweenThem() {
        // Те же восемь строк в четырёх проектах: промежутков три, а не семь.
        XCTAssertEqual(layout(groups(large: 3, compact: 5, perProject: 2)).listContent, 36 + 162 + 180 + 3 * 4)
    }

    func testWithoutPlayerAndPinsThereIsNoSidePanel() {
        let result = layout(groups(large: 1, compact: 2), player: false, pins: 0)
        XCTAssertFalse(result.hasSide)
        XCTAssertEqual(result.width, 572)
        XCTAssertEqual(result.height, 6 + (36 + 54 + 72 + 2 * 4) + 8)
    }

    func testManySessionsStopAtSixtyPercentOfScreenAndScroll() {
        let result = layout(groups(large: 0, compact: 20))
        XCTAssertEqual(32 + result.height, 589, "вместе с вырезом — 60% от 982")
        XCTAssertTrue(result.scrolls)
        XCTAssertEqual(result.listViewport, 589 - 32 - 6 - 8)
    }

    func testMusicWithoutSessionsIsPanelAloneWithCollapseRow() {
        let result = layout([], player: true, pins: 0)
        XCTAssertFalse(result.hasList)
        XCTAssertEqual(result.width, 312)
        XCTAssertEqual(result.height, 6 + (28 + 135 + 34) + 8)
    }

    func testPinMessageAddsItsHeightUnderTiles() {
        let plain = layout(groups(large: 0, compact: 1), player: false, pins: 4)
        let noted = layout(groups(large: 0, compact: 1), player: false, pins: 4, message: 30)
        XCTAssertEqual(plain.height, 6 + (28 + 20 + 8 + 86) + 8, "два ряда плиток: 40 + 6 + 40")
        XCTAssertEqual(noted.height - plain.height, 8 + 30)
    }

    func testOddPinCountTakesAnExtraRow() {
        XCTAssertEqual(layout([], player: false, pins: 5).height - layout([], player: false, pins: 4).height, 46)
    }
}
```

- [ ] **Шаг 2.** `swift test --filter IslandListLayoutTests` → не собирается.
- [ ] **Шаг 3. Код.**

```swift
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

    public static func make(groups: [ProjectGroup], hasPlayer: Bool, pinCount: Int, messageHeight: CGFloat = 0,
                            notchHeight: CGFloat, screenHeight: CGFloat) -> IslandListLayout {
        let hasList = !groups.isEmpty
        let hasSide = hasPlayer || pinCount > 0
        var list: CGFloat = 0
        if hasList {
            let rows = groups.flatMap(\.sessions).reduce(CGFloat(0)) { $0 + ($1.isLarge ? largeRow : compactRow) }
            list = headerHeight + rows + CGFloat(groups.count - 1) * groupGap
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
        }
        let room = max(0, (screenHeight * screenShare).rounded(.down) - notchHeight - pad - bottomPad)
        let viewport = min(list, max(room, side))
        let width = pad + (hasSide ? sideWidth : 0) + (hasSide && hasList ? gap : 0) + (hasList ? listWidth : 0) + pad
        return IslandListLayout(hasSide: hasSide, hasList: hasList, width: width, height: pad + max(side, viewport) + bottomPad,
                                listContent: list, listViewport: viewport)
    }
}
```

- [ ] **Шаг 4.** `swift test --filter IslandListLayoutTests` → 8 тестов прошли. Коммит `feat(core): sizes of the open list — side panel, sessions by project, 60% screen limit with a scrolling list`.

## Задача 5. Модель: группы и размеры списка

**Файлы:** `Sources/topbar/IslandViewModel.swift`.

- [ ] **Шаг 1.** Рядом с `size`:

```swift
    /// Раскрытый список: сессии по проектам и размеры панели. Считаются вместе с размером окна.
    private(set) var groups: [ProjectGroup] = []
    private(set) var listLayout = IslandListLayout.make(groups: [], hasPlayer: false, pinCount: 0, notchHeight: 32, screenHeight: 900)
```

В `recomputeLayout()` перед `size = computeSize()`:

```swift
        groups = ProjectGroup.make(presenter.sessions)
        listLayout = IslandListLayout.make(groups: groups, hasPlayer: presenter.mediaActive, pinCount: icons?.pinnedRow.count ?? 0,
                                           messageHeight: pinMessageHeight, notchHeight: geometry?.notchHeight ?? 32,
                                           screenHeight: geometry?.screen.frame.height ?? 900)
```

```swift
    /// Высота строки «значок не открылся» под плитками: текст в ширину панели без полей.
    private var pinMessageHeight: CGFloat {
        guard let message = icons?.message else { return 0 }
        let width = IslandListLayout.sideWidth - 2 * IslandListLayout.sidePad
        let box = (message as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
                                                     attributes: [.font: NSFont.systemFont(ofSize: 11)])
        return ceil(box.height)
    }
```

- [ ] **Шаг 2.** `computeSize()`, ветка `.list`: `return CGSize(width: listLayout.width, height: listLayout.height)`. Удалить `listWidth` и `lastPinnedRowHeight`. `iconsChanged()` — пересчитать и пересобрать остров, если размер изменился:

```swift
    private func iconsChanged() {
        guard presenter.mode == .list else { return }
        let before = size
        recomputeLayout()
        guard size != before else { return }
        withAnimation(Look.reduceMotion ? nil : .easeOut(duration: 0.15)) { objectWillChange.send() }
        onLayoutChange?()
    }
```

- [ ] **Шаг 3.** `var onEditPins: (() -> Void)?` рядом с `onLayoutChange` — кнопка «Изменить».
- [ ] **Шаг 4.** Не коммитить: размер окна уже новый, а вид ещё старый — остров в этом состоянии нарисован неверно. Задачи 5–7 — одна зелёная единица с одним коммитом в конце задачи 7.

## Задача 6. Вид: панель слева

**Файлы:** создать `Sources/topbar/SidePanelView.swift`; `git mv Sources/topbar/PinnedRow.swift Sources/topbar/PinTilesView.swift`; `Sources/topbar/PlayerView.swift`.

- [ ] **Шаг 1. Плеер 135 пт.** В `PlayerView`: `static let height = IslandListLayout.playerHeight`; у `VStack` отступы 12 → явные: между шапкой и полосой 12, между полосой и кнопками 8; горизонтальные и верхний отступы убрать (их даёт панель). `OpenSourceRow`: обложка 64 с радиусом 13, промежуток 12, название 14, подпись 12, внутренний отступ строки убрать. Время у полосы — 11 пт. Кнопки — промежуток 26.
- [ ] **Шаг 2. Плитки.** `PinTilesView` вместо `PinnedRowView`; `PinnedRowMetrics`, `FlowRows`, `ListFooterInfo` удалить.

```swift
struct PinTilesView: View {
    @ObservedObject var icons: MenuBarListModel
    let onPress: (MenuBarEntry) -> Void
    let onEdit: () -> Void

    var body: some View {
        let m = IslandListLayout.self
        VStack(alignment: .leading, spacing: m.pinsHeaderGap) {
            HStack(spacing: 5) {
                Image(systemName: "pin.fill").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(45))
                Text("Закреплённые значки")
                Spacer(minLength: 6)
                Button("Изменить", action: onEdit).buttonStyle(QuietButtonStyle(compact: true))
                    .help("Открыть настройку значков строки меню")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Look.muted)
            .frame(height: m.pinsHeader)
            .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: m.tileGap), GridItem(.flexible())], spacing: m.tileGap) {
                ForEach(icons.pinnedRow) { entry in
                    PinTile(entry: entry, image: icons.icons[entry.bundleId]) { onPress(entry) }
                }
            }
            if let message = icons.message {
                Text(message).font(.system(size: 11)).foregroundStyle(Color(red: 1, green: 0.7, blue: 0.25))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
```

`PinTile` — прежний `PinnedIconButton` с новыми размерами: высота 40, иконка 18, название 12 пт `lineLimit(2)` с `minimumScaleFactor(0.9)`, отступы 10, подложка `Color.white.opacity(hovering ? 0.14 : 0.06)` с радиусом 11, растянут на всю ячейку (`frame(maxWidth: .infinity, alignment: .leading)`); значок под вырезом — прозрачность 0,55; подсказки и подписи доступа прежние. Кнопка «Изменить» у `QuietButtonStyle(compact:)` выше заголовка (22 пт при 20) — проверить на снимке, при наезде уменьшить вертикальный отступ кнопки параметром стиля.

- [ ] **Шаг 3. Панель.**

```swift
/// Панель слева в раскрытом списке: плеер, под ним закреплённые значки. Без сессий в ней же стоит «Свернуть»: шапки списка нет.
struct SidePanelView: View {
    @ObservedObject var model: IslandViewModel
    let showsCollapse: Bool

    var body: some View {
        let m = IslandListLayout.self
        let hasPins = !(model.icons?.pinnedRow.isEmpty ?? true)
        VStack(alignment: .leading, spacing: 0) {
            if model.presenter.mediaActive { PlayerView(model: model) }
            if model.presenter.mediaActive, hasPins {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.vertical, 14)
            }
            if let icons = model.icons, hasPins {
                PinTilesView(icons: icons, onPress: { model.pressPinned($0) }, onEdit: { model.onEditPins?() })
            }
            if showsCollapse {
                HStack { Spacer(); Button("Свернуть") { model.collapse() }.buttonStyle(QuietButtonStyle(compact: true)) }
                    .frame(height: m.collapseRow, alignment: .bottom)
            }
            Spacer(minLength: 0)
        }
        .padding(m.sidePad)
        .frame(width: m.sideWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.051, green: 0.055, blue: 0.071)))   // #0d0e12
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }
}
```

- [ ] **Шаг 4.** Не коммитить и не ждать сборки: старый `ListView` ещё зовёт удалённые `PinnedRowMetrics` и `ListFooterInfo`. Собирается после задачи 7.

## Задача 7. Вид: список сессий по проектам

**Файлы:** `Sources/topbar/IslandView.swift`.

- [ ] **Шаг 1.** `ListView` целиком:

```swift
struct ListView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        let m = IslandListLayout.self
        let layout = model.listLayout
        HStack(alignment: .top, spacing: m.gap) {
            if layout.hasSide { SidePanelView(model: model, showsCollapse: !layout.hasList).riseIn(0) }
            if layout.hasList {
                VStack(spacing: 0) {
                    header
                    if layout.scrolls {
                        ScrollView(.vertical, showsIndicators: false) { projects }
                    } else {
                        projects
                    }
                }
                .frame(width: m.listWidth, height: layout.listViewport, alignment: .top)
            }
        }
        .padding(.horizontal, m.pad).padding(.top, m.pad).padding(.bottom, m.bottomPad)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ForEach(Array(model.presenter.listSummaryChips.enumerated()), id: \.offset) { _, chip in
                HStack(spacing: 6) { StatusDot(status: chip.status); Text(chip.text).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Button("Свернуть") { model.collapse() }.buttonStyle(QuietButtonStyle(compact: true))
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color(white: 0.85))
        .padding(.leading, 14).padding(.trailing, 8).padding(.bottom, 4)
        .frame(height: IslandListLayout.headerHeight)
    }

    private var projects: some View {
        VStack(spacing: IslandListLayout.groupGap) {
            ForEach(Array(model.groups.enumerated()), id: \.element.id) { index, group in
                ProjectBlock(group: group, onOpen: { model.rowTapped($0) }, onClose: { model.close($0) }).riseIn(index + 1)
            }
        }
    }
}
```

Шапка стоит над прокруткой: «Свернуть» и сводка видны всегда.

- [ ] **Шаг 2.** Блок проекта: имя слева на высоте первой строки, справа строки.

```swift
struct ProjectBlock: View {
    let group: ProjectGroup
    let onOpen: (Session) -> Void
    let onClose: (Session) -> Void

    var body: some View {
        let first = group.sessions.first.map { $0.isLarge ? IslandListLayout.largeRow : IslandListLayout.compactRow } ?? IslandListLayout.compactRow
        HStack(alignment: .top, spacing: 0) {
            Text(group.project)
                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(white: 0.8)).lineLimit(1)
                .padding(.leading, 14).padding(.trailing, 6)
                .frame(width: 116, height: first, alignment: .leading)
                .help(group.root)
            VStack(spacing: 0) {
                ForEach(group.sessions) { row in
                    SessionRow(row: row, onOpen: { onOpen(row.session) }, onClose: { onClose(row.session) })
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Проект \(group.project)")
    }
}
```

- [ ] **Шаг 3.** `SessionRow` и `RowView` принимают `GroupedSession` вместо `Session` + `SessionLabel`. Логика креста и «Закрыть?» не меняется (`.claude/rules/session-close.md`). `RowView`:
  - крупная (`row.isLarge`): как сейчас, высота 54; крупно `row.title`, рядом `row.branch`; вторая строка — `row.detail`;
  - однострочная: высота 36, радиус подложки 11, `HStack(spacing: 10)`: точка, имя 13 полужирным (`frame(maxWidth: строка × 0,48)` через `layoutPriority`, одна строка), ветка 12 приглушённым, `row.detail` 11,5 цветом `Color(white: 0.58)` с `layoutPriority(-1)`, справа статус словом;
  - место под «Закрыть?» (`armedSlot`) в обеих одинаковое.
  Имя сессии в строке — `label.title` → `row.title`; `model.label(for:)` остаётся только у карточки.
- [ ] **Шаг 4.** Удалить `Sources/TopbarCore/FlowLines.swift` и `Tests/TopbarCoreTests/FlowLinesTests.swift` (`grep -rn "FlowLines" Sources Tests` пусто). `swift build && swift test --filter IslandPresenterTests`.
- [ ] **Шаг 5.** Пробный экземпляр, восемь сессий в шести папках + `--debug-fake-player`, шесть закреплённых значков (у пробной копии свои настройки — закрепить в её списке). Сверить со спекой: 880 × 444, имена проектов, крупные и однострочные строки, плитки. Снимки сравнить с макетом. Один коммит на задачи 5–7, по путям всех тронутых файлов: `feat(island): the open list is a side panel — player and pinned tiles on the left, sessions grouped by project on the right`.

## Задача 8. «Изменить» открывает настройку значков

**Файлы:** `Sources/topbar/MenuController.swift`, `Sources/topbar/AppDelegate.swift`.

- [ ] **Шаг 1.** В `MenuController` рядом с `showSetupGuide()`:

```swift
    /// Настройка значков, открытая с острова (кнопка «Изменить» у закреплённых): то же окно, что по правому клику по знаку.
    func showIconSettings() {
        guard let frame = iconFrame else { return }
        list.show(anchoredTo: frame)
    }
```

- [ ] **Шаг 2.** В `AppDelegate` после `model.icons = menu.iconModel`: `model.onEditPins = { [weak self] in self?.menu.showIconSettings() }`.
- [ ] **Шаг 3.** Пробный экземпляр: «Изменить» → окно настройки под знаком; открепить значок → плитка пропала, остров стал ниже без скачка. Коммит `feat(island): «Изменить» next to pinned icons opens the icon settings`.

## Задача 9. Приёмка и правила

- [ ] **Шаг 1.** Пройти весь «Сценарий приёмки» спеки на пробном экземпляре; отдельно — 20 сессий (прокрутка, 60%), карточка поверх открытого списка и возврат, «Уменьшить движение», музыка без сессий (312 пт, «Свернуть» в панели), нет доступа и нет музыки (572 пт).
- [ ] **Шаг 2.** `swift test` целиком — один раз, перед отчётом.
- [ ] **Шаг 3.** Правила — тем же коммитом, что закрывает работу:
  - новый `.claude/rules/island-list.md`: остров раскрывается под строкой меню и её не накрывает; сессии по проектам; панель слева; сводка в шапке — с цитатами владельца от 2026-12-10 из спеки;
  - в `.claude/rules/menu-bar-icons.md` строку о ряде закреплённых заменить: плитки в панели, заголовок и название у каждого остаются, значков не больше восьми и все с подписями (режима «одни иконки» нет).
- [ ] **Шаг 4.** В спеке сверху дописать, в какой ветке сделано (ветку назначает владелец до первого коммита кода) и что осталось непроверенным вживую. Отчёт владельцу с предложением, как интегрировать; решает он.

---

## Как проверять оболочку

Пробный экземпляр, а не приложение владельца (память: «Пробный экземпляр», «Карточка перед перезапуском», «Не включать за владельца», «Замок экрана и клики», «Снимок окна врёт»):
- копия `build/topbar.app` в каталоге-черновике с другим `CFBundleIdentifier`, `open -n --env CFFIXED_USER_HOME="${TMPDIR}h" … --args --skip-onboarding --debug-fake-player`; перед и после — `defaults delete <id>`;
- события — мостом этой копии с тем же `CFFIXED_USER_HOME` и `CLAUDE_PID=0`; разные `projectDir` дают разные проекты;
- после запуска — `winlist topbar`: только ожидаемые окна, нет окна ошибки;
- клики — после проверки, что экран не под замком и какое приложение впереди; «мимо» — по своему окну-мишени;
- движение (мигание, пружина) подтверждать записью экрана.

## Чего в плане нет
- Карточки разрешения и вопроса не меняются.
- Вогнутых уголков между вырезом и панелью нет (спека, «Что решено»).
- Сборка worktree под имя репозитория — отдельная доработка.
