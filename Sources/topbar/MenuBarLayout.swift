import AppKit
import ApplicationServices
import CoreGraphics
import TopbarCore

/// Что сейчас лежит в строке меню встроенного экрана. Окна значков видны через список окон без особых разрешений;
/// чей значок — не узнать (на macOS 26 все они принадлежат «Пункту управления»), да это и не нужно: важны только места.
enum MenuBarLayout {
    /// Длина значка topbar в строке меню (окно значка шире на 16 пунктов отступов).
    static let controlIconLength: CGFloat = 20

    /// До macOS 27 у каждого значка своё окно и место задаёт приложение. С 27 всю строку рисует одно окно, порядок помнит
    /// система, а спрятанные значки приложениям не отдаются.
    static let hasItemWindows = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27

    /// Рамки значков в строке меню (в координатах экрана с началом слева вверху), без окон самого острова.
    static func statusItemFrames(on screen: NSScreen) -> [CGRect] {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let display = CGDisplayBounds(id)
        let me = ProcessInfo.processInfo.processIdentifier
        var frames: [CGRect] = []
        for window in list {
            guard (window[kCGWindowLayer as String] as? Int) == 25,
                  let dict = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict) else { continue }
            guard abs(rect.minY - display.minY) <= 1, rect.height >= 18, rect.height <= 40,
                  rect.minX >= display.minX, rect.maxX <= display.maxX + 1 else { continue }
            // Окно острова (наше, всегда накрывает центр выреза) значком не считается.
            if (window[kCGWindowOwnerPID as String] as? Int32) == me, rect.minX <= display.midX, rect.maxX >= display.midX { continue }
            frames.append(rect)
        }
        return frames
    }

    enum FreeSpace: Equatable {
        case unknown          // строка меню сейчас не видна (полноэкранное окно) — значков не разглядеть
        case unlimited        // строка видна, значков справа от выреза нет
        case points(CGFloat)  // место до первого значка
    }

    /// Свободное место справа от выреза до первого значка. Значки, лежащие в зоне выреза, не считаются: система их всё
    /// равно не показывает.
    static func freeSpaceRightOfNotch(on screen: NSScreen, notchWidth: CGFloat) -> FreeSpace {
        guard hasItemWindows else { return freeSpaceFromMenuBarAgent(on: screen, notchWidth: notchWidth) }
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return .unknown }
        let frames = statusItemFrames(on: screen)
        guard !frames.isEmpty else { return .unknown }
        let notchRight = CGDisplayBounds(id).midX + notchWidth / 2
        let starts = frames
            .filter { $0.maxX > notchRight + 1 && $0.width > 0 }
            .map(\.minX)
            .filter { $0 >= notchRight - 1 }
        guard let first = starts.min() else { return .unlimited }
        return .points(max(0, first - notchRight))
    }

    /// macOS 27: всю строку рисует `MenuBarAgent`, рамки значков есть только в его дереве «Универсального доступа» (и тогда,
    /// когда строка спрятана полноэкранным окном). Значки процесса `skipping` не берутся; nil — дерево не прочиталось.
    private static func agentBar(on display: CGRect, skipping: pid_t? = nil) -> (items: [CGRect], overflow: CGRect?)? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let element = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.15)
        guard let windows = axAttribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for window in windows {
            // Строка другого монитора лежит в других координатах.
            guard let bounds = axFrame(window), abs(bounds.minX - display.minX) <= 1, abs(bounds.minY - display.minY) <= 1,
                  let children = axAttribute(window, kAXChildrenAttribute) as? [AXUIElement], !children.isEmpty else { continue }
            var items: [CGRect] = []
            var overflow: CGRect?
            for child in children {
                guard let frame = axFrame(child) else { continue }
                if axAttribute(child, "AXIdentifier") as? String == "menu-bar-overflow-indicator" { overflow = frame; continue }
                if let skipping, let owner = (axAttribute(child, kAXChildrenAttribute) as? [AXUIElement])?.first {
                    var pid: pid_t = 0
                    if AXUIElementGetPid(owner, &pid) == .success, pid == skipping { continue }
                }
                items.append(frame)
            }
            // Окон строки несколько (по столам) с одним и тем же содержимым: хватает первого непустого, а замер идёт на
            // главном потоке раз в пару секунд.
            return (items, overflow)
        }
        return nil
    }

    /// macOS 27: нажать значок приложения его кнопкой в дереве `MenuBarAgent` — она есть и при спрятанной строке меню.
    static func pressThroughMenuBarAgent(pid: pid_t, index: Int) -> Bool {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first,
              let windows = axAttribute(AXUIElementCreateApplication(agent.processIdentifier), kAXChildrenAttribute) as? [AXUIElement] else { return false }
        for window in windows {
            var buttons: [(element: AXUIElement, minX: CGFloat)] = []
            for group in axAttribute(window, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                for child in axAttribute(group, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                    var owner: pid_t = 0
                    guard AXUIElementGetPid(child, &owner) == .success, owner == pid,
                          axAttribute(child, kAXRoleAttribute) as? String == kAXButtonRole, let frame = axFrame(group) else { continue }
                    buttons.append((child, frame.minX))
                }
            }
            guard !buttons.isEmpty else { continue }
            return press(buttons.sorted { $0.minX < $1.minX }[min(index, buttons.count - 1)].element)
        }
        return false
    }

    /// Нажать значок. С macOS 27 открытое им меню держит ответ до таймаута: `cannotComplete` там значит, что значок нажат,
    /// а ждать дольше полусекунды незачем.
    static func press(_ element: AXUIElement) -> Bool {
        if !hasItemWindows { AXUIElementSetMessagingTimeout(element, 0.5) }
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        return result == .success || (!hasItemWindows && result == .cannotComplete)
    }

    /// Без доступа значков не разглядеть, а накрывать их нельзя: считаем, что места справа нет, и всё уходит в левое ухо.
    private static func freeSpaceFromMenuBarAgent(on screen: NSScreen, notchWidth: CGFloat) -> FreeSpace {
        guard AXIsProcessTrusted() else { return .points(0) }
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return .unknown }
        let display = CGDisplayBounds(id)
        guard let bar = agentBar(on: display),
              let free = MenuBarSpace.freeRightOfNotch(items: bar.items, overflowButton: bar.overflow,
                                                       notchRight: Double(display.midX + notchWidth / 2)) else { return .unknown }
        return .points(CGFloat(free))
    }

    /// macOS 27: какое место задать новому выталкивателю, чтобы он встал впритык слева от знака (`PusherSeat`); nil — без
    /// «Универсального доступа», строка не прочиталась или черте у знака нет места (строка переполнена).
    static func pusherSeed(on screen: NSScreen, control: CGRect) -> Double? {
        guard AXIsProcessTrusted(),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let bar = agentBar(on: CGDisplayBounds(id), skipping: ProcessInfo.processInfo.processIdentifier) else { return nil }
        // Ширина окна черты — до 24 пт.
        guard PusherSeat.hasRoom(controlMinX: Double(control.minX), overflow: bar.overflow, dividerWidth: 24) else { return nil }
        return PusherSeat.seed(others: bar.items, controlMinX: Double(control.minX))
    }

    /// Свободное место слева от выреза: от правого края последнего меню приложения, которому сейчас принадлежит строка меню
    /// («Справка» у большинства), до выреза. Меню — не окна: их видно только через «Универсальный доступ»; без него — `.unknown`
    /// (уши ведут себя как раньше). Положение берётся относительно левого края экрана, на котором меню нарисованы: на всех
    /// экранах они лежат одинаково.
    static func freeSpaceLeftOfNotch(on screen: NSScreen, notchWidth: CGFloat) -> FreeSpace {
        guard AXIsProcessTrusted(),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let app = NSWorkspace.shared.menuBarOwningApplication else { return .unknown }
        let display = CGDisplayBounds(id)
        let notchLeft = display.midX - notchWidth / 2
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // Зависшее приложение не должно подвешивать остров: ответа ждём недолго.
        AXUIElementSetMessagingTimeout(element, 0.15)
        guard let bar = axAttribute(element, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let items = axAttribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return .unknown }
        for item in items.reversed() {
            guard let frame = axFrame(item), frame.width > 0 else { continue }
            // Экран, на котором лежит это меню (строка меню может быть на другом мониторе).
            var shown: CGDirectDisplayID = 0, count: UInt32 = 0
            let origin = CGDisplayBounds(CGGetDisplaysWithPoint(CGPoint(x: frame.midX, y: frame.midY), 1, &shown, &count) == .success && count > 0 ? shown : id).minX
            let maxX = display.minX + (frame.maxX - origin)
            // Меню, которые система убрала за вырез (не поместились), не считаются.
            guard display.minX + (frame.minX - origin) < notchLeft else { continue }
            return .points(max(0, notchLeft - maxX))
        }
        // У приложения со строкой меню всегда есть хотя бы меню Apple: пустой список значит «меню ещё не прочитались» (Zoom
        // сразу после перехода), а не «места вдоволь» — иначе уши на миг раздуваются во всю ширину и накрывают «Справку».
        return .unknown
    }

    private static func axAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func axFrame(_ element: AXUIElement) -> CGRect? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, [kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &values) == .success,
              let list = values as? [AnyObject], list.count == 2 else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        let pos = list[0] as CFTypeRef, dim = list[1] as CFTypeRef
        guard CFGetTypeID(pos) == AXValueGetTypeID(), AXValueGetValue(pos as! AXValue, .cgPoint, &point),
              CFGetTypeID(dim) == AXValueGetTypeID(), AXValueGetValue(dim as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}
