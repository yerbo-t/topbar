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
    /// Растёт на каждом нажатии и остановке: чтение, начатое раньше, уже устарело.
    private var generation = 0

    func show(pid: pid_t, title: String) {
        if let target, target.pid == pid, target.title == title, task != nil { return }
        target = (pid, title)
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let generation = self?.generation else { return }
                let liked = MacStatsModel.isScreenOff ? nil : await Self.reader.read(pid: pid, title: title, press: nil)
                guard !Task.isCancelled, let self else { return }
                if !self.isPressing, self.generation == generation { self.state = liked.map { State(title: title, isLiked: $0) } }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        target = nil
        state = nil
        generation += 1
    }

    func toggle() {
        guard let target, let state, state.title == target.title, !isPressing else { return }
        isPressing = true
        generation += 1
        let mine = generation
        Task {
            // Нажимаем, только если сейчас не так, как владелец просит, и рисуем то, что прочитали после нажатия.
            let liked = await Self.reader.read(pid: target.pid, title: target.title, press: !state.isLiked)
            isPressing = false
            if generation == mine { self.state = liked.map { State(title: target.title, isLiked: $0) } }
        }
    }

    private static let reader = Reader()

    /// Обходы окна — по одному и вне главного потока; отменённый прерывается на полпути.
    private actor Reader {
        func read(pid: pid_t, title: String, press wanted: Bool?) async -> Bool? {
            guard AXIsProcessTrusted(), let found = find(pid: pid, title: title), let current = isLiked(found.heart) else { return nil }
            guard let wanted, current != wanted else { return current }
            // Пока обходили окно, трек мог смениться, а кнопки те же: перед нажатием название читается ещё раз.
            guard label(found.title, role: kAXStaticTextRole) == title,
                  AXUIElementPerformAction(found.heart, kAXPressAction as CFString) == .success else { return current }
            try? await Task.sleep(nanoseconds: 600_000_000)
            return find(pid: pid, title: title).flatMap { isLiked($0.heart) }
        }

        private func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var result: CFTypeRef?
            AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
            return result
        }

        private func isLiked(_ heart: AXUIElement) -> Bool? {
            (value(heart, kAXValueAttribute) as? NSNumber)?.boolValue
        }

        private func label(_ element: AXUIElement, role: String) -> String? {
            let names = role == kAXStaticTextRole ? [kAXValueAttribute] : [kAXDescriptionAttribute, kAXTitleAttribute]
            return names.compactMap { value(element, $0) as? String }.first { !$0.isEmpty }
        }

        private func find(pid: pid_t, title: String) -> (heart: AXUIElement, title: AXUIElement)? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 1)
            // Electron строит дерево страницы, только когда его об этом попросили.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            var controls: [LikeButton.Control] = [], elements: [AXUIElement] = [], seen = 0
            // Срок на обход: у зависшего приложения каждый вопрос ждал бы своё, а вопросов тысячи.
            let deadline = Date().addingTimeInterval(3)
            func walk(_ element: AXUIElement, _ path: [Int]) {
                seen += 1
                guard seen < 8000, path.count < 80, !Task.isCancelled, Date() < deadline else { return }
                AXUIElementSetMessagingTimeout(element, 1)
                let role = value(element, kAXRoleAttribute) as? String ?? ""
                if role == kAXButtonRole || role == kAXCheckBoxRole || role == kAXStaticTextRole,
                   let name = label(element, role: role) {
                    controls.append(.init(role: role, label: name, path: path))
                    elements.append(element)
                }
                for (index, child) in ((value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []).enumerated() {
                    walk(child, path + [index])
                }
            }
            for (index, window) in ((value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).enumerated() { walk(window, [index]) }
            guard Date() < deadline, !Task.isCancelled else { return nil }
            return LikeButton.find(in: controls, title: title).map { (elements[$0.heart], elements[$0.title]) }
        }
    }
}
