import AppKit
import SwiftUI
import Combine
import TopbarCore

/// Прозрачное окно без рамки у выреза встроенного экрана. Размер и видимость следуют за состоянием острова.
final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovable = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class IslandPanelController {
    private var panel = IslandPanel()
    /// Вид острова начинается в левом верхнем углу экрана, и фигура в нём задана от этого угла; сам вид сдвигается внутри окна
    /// вместе с каждым изменением рамки окна. Так перемена окна (объединение на время перехода и сжатие после него) фигуру
    /// не трогает, и пружине SwiftUI нечего пересчитывать.
    private let host: NSHostingView<IslandView>
    private let container = NSView()
    /// Шея раскрытого списка — вогнутые уголки у выреза — лежит в строке меню, куда окно списка не заходит: прозрачная часть
    /// окна перехватывала бы клики по меню. Поэтому, когда переход закончился, её рисует своё окно, которое кликов не принимает.
    private var neckPanel: IslandPanel?
    private let model: IslandViewModel

    init(model: IslandViewModel) {
        self.model = model
        host = NSHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        container.addSubview(host)
        panel.contentView = container
        model.onLayoutChange = { [weak self] in self?.layout() }
        // Значки в строке меню появляются и пропадают сами; пока остров свёрнут, следим за свободным местом.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.mode == .collapsed else { return }
                if self.model.refreshMenuBarSpace() { self.layout() }
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        spaceTimer = timer
        watchOutsideClicks()
        // macOS 27: значки спрятали или вернули — правое ухо перемеряем сразу, иначе до трёх секунд оно лежит поверх
        // вернувшихся. Строка перестраивается не мгновенно, поэтому несколько раз.
        toggleObserver = NotificationCenter.default.addObserver(forName: MenuBarHider.didToggle, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard !MenuBarLayout.hasItemWindows else { return }
                for delay in [0.15, 0.4, 1.2] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.model.mode == .collapsed else { return }
                        if self.model.refreshMenuBarSpace(force: true, immediate: true) { self.layout() }
                    }
                }
            }
        }
        // Другое приложение — другие меню слева от выреза: место перемеряем сразу, не дожидаясь таймера (к этому уведомлению
        // строка меню уже принадлежит новому приложению). Значки справа от смены приложения не меняются и тут не меряются.
        // Тяжёлое приложение (Zoom) в момент перехода меню не отдаёт — тогда уши остались бы от прежнего, пока таймер
        // не подтвердит место дважды (до 5 с); поэтому меряем ещё дважды, когда меню уже прочитаются.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.remeasureLeft()
                for delay in [0.5, 1.5] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.remeasureLeft() }
                }
            }
        }
    }

    private func remeasureLeft() {
        guard model.mode == .collapsed else { return }
        if model.refreshMenuBarSpace(force: true, immediate: true, onlyLeft: true) { layout() }
    }

    private var spaceTimer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var toggleObserver: NSObjectProtocol?
    private var clickMonitors: [Any] = []

    /// Клик мимо острова сворачивает раскрытый список. Карточки (вопрос, разрешение) не трогаем: на них надо ответить, и
    /// случайный клик по соседнему окну её не уберёт. Нажатия в чужих окнах видит глобальный монитор (разрешений для мыши не
    /// нужно), в окнах самого приложения — локальный.
    private func watchOutsideClicks() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let check: () -> Void = { [weak self] in
            guard let self, self.model.mode == .list else { return }
            let point = NSEvent.mouseLocation
            // Полоса у выреза — всё ещё остров, хотя окна списка там нет: клик по ней не «мимо», как не был им клик
            // по верху прежнего списка, который эту полосу накрывал.
            guard !self.panel.frame.contains(point), !self.stripFrame.insetBy(dx: 0, dy: -2).contains(point) else { return }
            self.model.collapse()
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in MainActor.assumeIsolated(check) }) { clickMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in MainActor.assumeIsolated(check); return event }) { clickMonitors.append(local) }
    }

    /// «Указатель на острове» узнаётся по его положению (`IslandHover`), а не наведением на фигуру: у раскрытого списка фигуры
    /// на вырезе нет, и список закрывался бы под указателем, который с выреза не уходил.
    private var pointerTimer: Timer?
    private var hover = IslandHover()
    /// Где указатель считается «на острове»: свёрнутый остров и карточка — их рамка, раскрытый список — панель и полоса
    /// у выреза, где стоял свёрнутый остров.
    private var hoverFrames: [NSRect] = []
    private var stripFrame = NSRect.zero

    private func watchPointer(_ on: Bool) {
        guard on != (pointerTimer != nil) else { return }
        pointerTimer?.invalidate()
        pointerTimer = nil
        guard on else { return }
        hover.appeared(frames: hoverFrames, pointer: NSEvent.mouseLocation)
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let inside = self.hover.sample(frames: self.hoverFrames, pointer: NSEvent.mouseLocation) else { return }
                self.model.hover(inside)
            }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }

    private var settleWork: DispatchWorkItem?
    private var hideCheck: DispatchWorkItem?
    // Без отскока: свёрнутый остров встаёт ровно в свой размер, а не сжимается меньше и возвращается.
    private let spring = Animation.spring(response: 0.36, dampingFraction: 1)

    /// Пересчитать окно по текущему состоянию. Остров «вырастает из выреза»: окно на время перехода покрывает и старую, и новую
    /// фигуру, а саму фигуру двигает пружина SwiftUI; когда она успокоилась, окно сжимается до итогового размера (иначе прозрачная
    /// часть окна перехватывала бы клики).
    func layout() {
        model.geometry = NotchGeometry.find()
        if model.mode == .collapsed { model.refreshMenuBarSpace() }
        model.recomputeLayout()
        settleWork?.cancel()
        guard let geometry = model.geometry, model.mode != .hidden else {
            watchPointer(false)
            // Экран с вырезом на миг пропадает из списка при переходе между столами: остров сразу не прячем, а проверяем снова.
            // Спрятанного острова это касается так же: без повторной проверки первая сессия или карточка не появились бы
            // до следующего события.
            if model.geometry == nil, model.mode != .hidden {
                hideCheck?.cancel()
                let check = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    // Экран вернулся: пересчёт, пропущенный, пока его не было, надо провести. Иначе новое содержимое остаётся
                    // в окне прежнего размера — карточка в окне свёрнутого острова не видна вовсе, в окне списка обрезана.
                    if NotchGeometry.find() == nil { self.hide() } else { self.layout() }
                }
                hideCheck = check
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: check)
                return
            }
            hide()
            return
        }
        let size = model.size
        let screen = geometry.screen.frame
        let top = screen.maxY - model.topInset
        // Рамка — в целых пунктах: половинная при каждом пересчёте округлялась бы по-разному, и свёрнутый остров возвращался
        // на пункт уже или шире, чем был.
        let target = NSRect(x: (screen.midX + model.centerShift - size.width / 2).rounded(), y: top - size.height,
                            width: size.width, height: size.height)
        let notchFrame = NSRect(x: screen.midX - geometry.notchWidth / 2, y: screen.maxY - geometry.notchHeight, width: geometry.notchWidth, height: geometry.notchHeight)
        switch model.mode {
        case .collapsed:
            stripFrame = target
            hoverFrames = [target]
        case .list:
            // Свёрнутого острова перед этим не было (или он был на другом экране): полоса — сам вырез.
            if !stripFrame.intersects(notchFrame) { stripFrame = notchFrame }
            hoverFrames = [stripFrame, target]
        default:
            hoverFrames = [target]
        }
        let body = span(target, on: screen)
        let notch = span(notchFrame, on: screen)
        let isList = model.mode == .list
        let figure = IslandFigure(rest: stripFrame.intersects(notchFrame) ? span(stripFrame, on: screen) : notch,
                                  neck: isList ? notch : body, body: body, shoulder: geometry.notchHeight,
                                  drop: screen.maxY - geometry.notchHeight - target.minY, radius: model.cornerRadius)
        watchPointer(true)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !panel.isVisible {
            // Каждое появление — в новом окне: спрятанное окно «на всех столах» система может оставить лишь на части
            // столов, и новый показ его на остальные не возвращает (2026-11-12 так пропадали список значков и мини-знак).
            panel.contentView = NSView()
            panel = IslandPanel()
            panel.contentView = container
            // Первое появление: из выреза в нужный размер.
            place(reduceMotion ? target : target.union(notchFrame), on: screen)
            model.figure = reduceMotion ? figure : IslandFigure(rest: notch, neck: notch, body: notch, shoulder: geometry.notchHeight, drop: 0, radius: 11)
            panel.orderFrontRegardless()
            if reduceMotion {
                settle(target, figure, on: screen)
            } else {
                DispatchQueue.main.async { [self] in withAnimation(spring) { model.figure = figure } }
                settleLater(target, figure, on: screen)
            }
            return
        }

        let old = panel.frame
        // Окно на месте — ещё не значит, что фигура на месте: пока список сворачивается, окно остаётся большим, и повторное
        // раскрытие совпадает с ним. Прыжок фигуры без пружины посреди прежней анимации SwiftUI не показывает: чёрное сжимается
        // дальше, а подвал списка рисуется без подложки или остров застревает свёрнутым.
        if reduceMotion || (old == target && model.figure == figure) {
            model.figure = figure
            settle(target, figure, on: screen)
            return
        }
        // Окно = объединение старой и новой фигуры; фигура задана от угла экрана и при этом не сдвигается, пружина ведёт её
        // от того места, где она нарисована.
        place(old.union(target), on: screen)
        withAnimation(spring) { model.figure = figure }
        if !isList { removeNeck() }
        settleLater(target, figure, on: screen)
    }

    private func span(_ frame: NSRect, on screen: NSRect) -> IslandFigure.Span {
        IslandFigure.Span(x: frame.minX - screen.minX, width: frame.width)
    }

    private func settleLater(_ target: NSRect, _ figure: IslandFigure, on screen: NSRect) {
        let work = DispatchWorkItem { [weak self] in self?.settle(target, figure, on: screen) }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Переход закончился: окно сжимается до итоговой рамки, а шею списка показывает отдельное окно.
    private func settle(_ target: NSRect, _ figure: IslandFigure, on screen: NSRect) {
        if figure.neck == figure.body { removeNeck() } else { showNeck(figure, on: screen) }
        place(target, on: screen)
    }

    private func showNeck(_ figure: IslandFigure, on screen: NSRect) {
        // Целые пункты: вырез может начинаться с половины пункта, а окно система округлит сама, и шея съехала бы на пиксель.
        let frame = NSRect(x: screen.minX + figure.neck.x - IslandFigure.fillet, y: screen.maxY - figure.shoulder,
                           width: figure.neck.width + 2 * IslandFigure.fillet, height: figure.shoulder).integral
        guard neckPanel?.frame != frame else { return }
        neckPanel?.orderOut(nil)
        let neck = IslandPanel()
        neck.ignoresMouseEvents = true
        // Иначе система показывает и убирает панель с увеличением, и уголки на миг отходят от выреза и от списка.
        neck.animationBehavior = .none
        let view = NSHostingView(rootView: IslandOutline(figure: figure).fill(Color.black).offset(x: screen.minX - frame.minX))
        view.sizingOptions = []
        neck.contentView = view
        neck.setFrame(frame, display: true)
        neck.orderFrontRegardless()
        neckPanel = neck
    }

    /// Шею убираем чуть позже начала перехода: к этому времени её уже рисует окно острова, и уголки не мигают.
    private func removeNeck() {
        guard let neck = neckPanel else { return }
        neckPanel = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { neck.orderOut(nil) }
    }

    /// Поставить окно и сдвинуть вид в нём так, чтобы его левый верхний угол оставался в углу экрана. Вид доходит только
    /// до правого нижнего угла окна: размером с экран он держал бы лишние ~24 МБ под картинку, которой не видно.
    private func place(_ frame: NSRect, on screen: NSRect) {
        host.frame = NSRect(x: screen.minX - frame.minX, y: 0, width: frame.maxX - screen.minX, height: screen.maxY - frame.minY)
        panel.setFrame(frame, display: true)
    }

    /// Убрать остров: фигура сжимается в вырез, потом окно скрывается.
    private func hide() {
        guard panel.isVisible else { return }
        guard let geometry = model.geometry else {
            panel.orderOut(nil)
            removeNeck()
            return
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            removeNeck()
            return
        }
        let screen = geometry.screen.frame
        let notchFrame = NSRect(x: screen.midX - geometry.notchWidth / 2, y: screen.maxY - geometry.notchHeight, width: geometry.notchWidth, height: geometry.notchHeight)
        let notch = span(notchFrame, on: screen)
        place(panel.frame.union(notchFrame), on: screen)
        withAnimation(spring) {
            model.figure = IslandFigure(rest: notch, neck: notch, body: notch, shoulder: geometry.notchHeight, drop: 0, radius: 11)
        }
        removeNeck()
        let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
