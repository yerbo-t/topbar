import AppKit
import ApplicationServices
import TopbarCore

/// Записывает ряд системного Dock. На ходу Dock новый ряд не берёт, поэтому процесс перезапускается (0,2–0,5 с),
/// и здесь же убираются следы перезапуска. Замеры — `docs/specs/2026-12-11-dock-profiles.md`.
@MainActor
final class SystemDockWriter {
    private static let domain = "com.apple.dock" as CFString
    private static let autohideKey = "autohide"
    /// Автоскрытие в настройках Dock сейчас включено нами на время перезапуска: упади topbar в этот миг, его надо вернуть.
    private static let borrowedKey = "dockAutohideBorrowed"
    private static let bundleId = "com.apple.dock"

    /// Запущенный Dock считает, что должен прятаться, хотя в настройках этого нет: выключить можно только на обычном столе.
    private var isHiddenForNow = false
    private var observer: NSObjectProtocol?

    init() {
        if UserDefaults.standard.bool(forKey: Self.borrowedKey) { giveAutohideBack() }
    }

    /// Под замком «Универсальный доступ» окон не отдаёт: запомнить свёрнутые нечем, и перезапуск Dock развернул бы их.
    static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    static func preferences() -> [String: Any] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    /// Значение nil убирает настройку: у Dock останется размер по умолчанию.
    func write(_ values: [String: Any?]) async {
        let minimized = await Self.minimizedWindows()
        for (key, value) in values { Self.set(key, value as CFPropertyList?) }
        // На полноэкранном столе новый Dock выезжает поверх окна и больше не прячется. Запущенный с автоскрытием — не выезжает.
        let isAutohidden = (Self.preferences()[Self.autohideKey] as? NSNumber)?.boolValue ?? false
        let shouldHide = !isAutohidden && Self.isFullscreenDesktop
        if shouldHide {
            UserDefaults.standard.set(true, forKey: Self.borrowedKey)
            Self.set(Self.autohideKey, true as CFBoolean)
        }
        CFPreferencesAppSynchronize(Self.domain)
        await restart()
        if shouldHide {
            giveAutohideBack()
            isHiddenForNow = true
            watchDesktops()
        }
        await Self.minimizeAgain(minimized)
    }

    private static func set(_ key: String, _ value: CFPropertyList?) { CFPreferencesSetAppValue(key as CFString, value, domain) }

    private func giveAutohideBack() {
        Self.set(Self.autohideKey, false as CFBoolean)
        CFPreferencesAppSynchronize(Self.domain)
        UserDefaults.standard.removeObject(forKey: Self.borrowedKey)
    }

    private static var dock: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first { !$0.isTerminated } }

    /// Процесс Dock поднимает сама система. Завершаем его сразу, без прощания: уходя сам, он мог бы записать прежний ряд поверх нового.
    private func restart() async {
        guard let old = Self.dock?.processIdentifier else { return }
        kill(old, SIGKILL)
        for _ in 0..<300 {
            try? await Task.sleep(for: .milliseconds(20))
            if let new = Self.dock?.processIdentifier, new != old, Self.hasRow(new) { return }
        }
    }

    /// Ряд уже собран. Без «Универсального доступа» этого не узнать — тогда хватает того, что процесс на месте.
    private static func hasRow(_ pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return true }
        return !(attribute(element(pid), kAXChildrenAttribute) as? [AXUIElement] ?? []).isEmpty
    }

    // MARK: полноэкранный стол

    private static var isFullscreenDesktop: Bool { CGSSpaceGetType(CGSMainConnectionID(), CGSGetActiveSpace(CGSMainConnectionID())) != 0 }

    private func watchDesktops() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showOnDesktop() }
        }
    }

    private func showOnDesktop() {
        guard isHiddenForNow, !Self.isFullscreenDesktop else { return }
        isHiddenForNow = false
        // Пока владелец не включил автоскрытие сам.
        guard (Self.preferences()[Self.autohideKey] as? NSNumber)?.boolValue != true else { return }
        Self.coreDock("CoreDockSetAutoHideEnabled", (@convention(c) (UInt8) -> Void).self)?(0)
    }

    /// Закрытые вызовы Dock: нет их в новой версии macOS — обходимся без них.
    private static func coreDock<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    // MARK: свёрнутые окна

    /// При перезапуске Dock macOS разворачивает все свёрнутые окна. Запоминаем их, чтобы свернуть снова.
    private static func minimizedWindows() async -> [AXUIElement] {
        guard AXIsProcessTrusted() else { return [] }
        // Спрашиваем только тех, у кого есть окно не на экране: зависшая программа отвечает долго.
        let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))
        let pids = Set(windows.compactMap { window -> pid_t? in
            guard window[kCGWindowLayer as String] as? Int == 0, window[kCGWindowIsOnscreen as String] as? Bool != true else { return nil }
            return window[kCGWindowOwnerPID as String] as? pid_t
        }).intersection(regular)
        return await withTaskGroup(of: [Window].self) { group in
            for pid in pids {
                group.addTask {
                    (attribute(element(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [])
                        .filter { attribute($0, kAXMinimizedAttribute) as? Bool == true }.map(Window.init)
                }
            }
            return await group.reduce(into: []) { $0 += $1 }.map(\.element)
        }
    }

    /// Ссылка на окно чужой программы: сама по себе неизменна, вызовы по ней идут между процессами.
    private struct Window: @unchecked Sendable { let element: AXUIElement }

    private static func minimizeAgain(_ windows: [AXUIElement]) async {
        guard !windows.isEmpty else { return }
        // Окна разворачиваются не в один миг: сворачиваем каждое, как только оно развернулось.
        for _ in 0..<25 {
            for window in windows where attribute(window, kAXMinimizedAttribute) as? Bool == false {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    nonisolated private static func element(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.2)
        return element
    }

    nonisolated private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// Размер, которым значки нарисованы сейчас: длинный ряд система ужимает, и число в настройках о нём ничего не говорит.
    static func shownSize() -> Double? {
        guard AXIsProcessTrusted(), let pid = dock?.processIdentifier else { return nil }
        let lists = attribute(element(pid), kAXChildrenAttribute) as? [AXUIElement] ?? []
        guard let first = lists.lazy.compactMap({ (attribute($0, kAXChildrenAttribute) as? [AXUIElement])?.first }).first,
              let value = attribute(first, kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        AXValueGetValue(value as! AXValue, .cgSize, &size)
        return size.width > 0 ? min(size.width, size.height).rounded() : nil
    }
}

@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSGetActiveSpace") private func CGSGetActiveSpace(_ connection: Int32) -> UInt64
/// 0 — обычный стол, 4 — полноэкранный.
@_silgen_name("CGSSpaceGetType") private func CGSSpaceGetType(_ connection: Int32, _ space: UInt64) -> Int32
