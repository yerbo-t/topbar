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
    private let host: NSHostingView<IslandView>
    private let model: IslandViewModel

    init(model: IslandViewModel) {
        self.model = model
        host = NSHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        panel.contentView = host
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
    private let spring = Animation.spring(response: 0.36, dampingFraction: 0.84)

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
        let target = NSRect(x: screen.midX + model.centerShift - size.width / 2, y: top - size.height, width: size.width, height: size.height)
        let shapeTarget = ShapeRect(x: 0, width: size.width, height: size.height, radius: model.cornerRadius, topRadius: model.topRadius)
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
        watchPointer(true)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !panel.isVisible {
            // Каждое появление — в новом окне: спрятанное окно «на всех столах» система может оставить лишь на части
            // столов, и новый показ его на остальные не возвращает (2026-11-12 так пропадали список значков и мини-знак).
            panel.contentView = NSView()
            panel = IslandPanel()
            panel.contentView = host
            // Первое появление: из выреза в нужный размер.
            panel.setFrame(target, display: true)
            // Окно под вырезом (раскрытый список): панель вырастает из нижнего края выреза, а не из него самого.
            let notch = ShapeRect(x: (size.width - geometry.notchWidth) / 2, width: geometry.notchWidth,
                                  height: model.topInset > 0 ? 0 : geometry.notchHeight, radius: 11)
            model.shape = reduceMotion ? shapeTarget : notch
            panel.orderFrontRegardless()
            if !reduceMotion {
                DispatchQueue.main.async { [self] in withAnimation(spring) { model.shape = shapeTarget } }
            }
            return
        }

        let old = panel.frame
        // Окно на месте — ещё не значит, что фигура на месте: пока список сворачивается, окно остаётся большим, и повторное
        // раскрытие совпадает с ним. Прыжок фигуры без пружины посреди прежней анимации SwiftUI не показывает: чёрное сжимается
        // дальше, а подвал списка рисуется без подложки или остров застревает свёрнутым.
        if reduceMotion || (old == target && model.shape == shapeTarget) {
            panel.setFrame(target, display: true)
            model.shape = shapeTarget
            return
        }
        // Окно = объединение, фигура пока на прежнем месте — прыжка нет; следующим проходом пружина ведёт её к новой.
        let union = old.union(target)
        let oldShape = model.shape
        model.shape = ShapeRect(x: old.minX - union.minX + oldShape.x, y: union.maxY - old.maxY + oldShape.y, width: oldShape.width,
                                height: oldShape.height, radius: oldShape.radius, topRadius: oldShape.topRadius)
        panel.setFrame(union, display: true)
        let moved = ShapeRect(x: target.minX - union.minX, y: union.maxY - target.maxY, width: target.width, height: target.height,
                              radius: model.cornerRadius, topRadius: model.topRadius)
        DispatchQueue.main.async { [self] in withAnimation(spring) { model.shape = moved } }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.panel.setFrame(target, display: true)
            self.model.shape = shapeTarget      // та же картинка: окно сдвинулось ровно на смещение фигуры
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Убрать остров: фигура сжимается в вырез, потом окно скрывается.
    private func hide() {
        guard panel.isVisible else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || model.geometry == nil {
            panel.orderOut(nil)
            return
        }
        let notchWidth = model.geometry?.notchWidth ?? 200
        let notchHeight = model.geometry?.notchHeight ?? 32
        let current = model.shape
        // Окно под вырезом (остров прятался из раскрытого списка): панель втягивается к его нижнему краю.
        let isBelowNotch = model.geometry.map { panel.frame.maxY < $0.screen.frame.maxY - 1 } ?? false
        withAnimation(spring) {
            model.shape = ShapeRect(x: current.x + (current.width - notchWidth) / 2, y: current.y, width: notchWidth,
                                    height: isBelowNotch ? 0 : notchHeight, radius: 11)
        }
        let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
