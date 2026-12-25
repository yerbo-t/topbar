import AppKit
import TopbarCore

/// Сердечко играющего трека в «Яндекс Музыке»: читает его из окна приложения и нажимает по просьбе владельца. Пока раскрытый
/// список на экране, перечитывает сам: лайк могли поставить и в самом приложении.
@MainActor
final class LikeModel: ObservableObject {
    struct State: Equatable {
        var title: String
        var isLiked: Bool
    }

    /// `nil` — кнопки нет: другой плеер, нет доступа, окно закрыто или сердечко не найдено.
    @Published private(set) var state: State?
    private var task: Task<Void, Never>?
    private var target: (pid: pid_t, title: String)?
    private var isPressing = false

    func show(pid: pid_t, title: String) {
        if let target, target.pid == pid, target.title == title, task != nil { return }
        target = (pid, title)
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                let liked = await Self.read(pid: pid, title: title, press: nil)
                guard !Task.isCancelled, let self else { return }
                if !self.isPressing { self.state = liked.map { State(title: title, isLiked: $0) } }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        state = nil
    }

    func toggle() {
        guard let target, let state, state.title == target.title, !isPressing else { return }
        isPressing = true
        Task {
            // Нажимаем, только если сейчас не так, как владелец просит, и рисуем то, что прочитали после нажатия.
            let liked = await Self.read(pid: target.pid, title: target.title, press: !state.isLiked)
            isPressing = false
            if self.target?.title == target.title { self.state = liked.map { State(title: target.title, isLiked: $0) } }
        }
    }

    private nonisolated static func read(pid: pid_t, title: String, press wanted: Bool?) async -> Bool? {
        await Task.detached(priority: .userInitiated) {
            guard AXIsProcessTrusted(), let heart = heart(pid: pid, title: title) else { return nil }
            guard let wanted, isLiked(heart) != wanted else { return isLiked(heart) }
            guard AXUIElementPerformAction(heart, kAXPressAction as CFString) == .success else { return isLiked(heart) }
            try? await Task.sleep(nanoseconds: 600_000_000)
            return self.heart(pid: pid, title: title).flatMap(isLiked)
        }.value
    }

    private nonisolated static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
        return result
    }

    private nonisolated static func isLiked(_ heart: AXUIElement) -> Bool? {
        (value(heart, kAXValueAttribute) as? NSNumber)?.boolValue
    }

    private nonisolated static func heart(pid: pid_t, title: String) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        // Electron строит дерево страницы, только когда его об этом попросили.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var controls: [LikeButton.Control] = [], elements: [AXUIElement] = [], seen = 0
        func walk(_ element: AXUIElement, _ path: [Int]) {
            seen += 1
            guard seen < 8000, path.count < 80, !Task.isCancelled else { return }
            let role = value(element, kAXRoleAttribute) as? String ?? ""
            if role == kAXButtonRole || role == kAXCheckBoxRole || role == kAXStaticTextRole {
                let names = role == kAXStaticTextRole ? [kAXValueAttribute] : [kAXDescriptionAttribute, kAXTitleAttribute]
                if let label = names.compactMap({ value(element, $0) as? String }).first(where: { !$0.isEmpty }) {
                    controls.append(.init(role: role, label: label, path: path))
                    elements.append(element)
                }
            }
            for (index, child) in ((value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []).enumerated() {
                walk(child, path + [index])
            }
        }
        for (index, window) in ((value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).enumerated() { walk(window, [index]) }
        return LikeButton.find(in: controls, title: title).map { elements[$0] }
    }
}
