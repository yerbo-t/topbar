import AppKit
import TopbarCore

/// Следит за буфером обмена, пока владелец это включил. Того, что лежало в буфере до включения, не берёт.
@MainActor
final class ClipboardModel: ObservableObject {
    @Published private(set) var history = ClipboardHistory()
    private let pasteboard: NSPasteboard
    private var task: Task<Void, Never>?

    init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    var isDenied: Bool {
        if #available(macOS 15.4, *) { return pasteboard.accessBehavior == .alwaysDeny }
        return false
    }

    func start() {
        guard task == nil else { return }
        var seen = pasteboard.changeCount
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.pasteboard.changeCount != seen else { continue }
                seen = self.pasteboard.changeCount
                self.take()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        history.clear()
    }

    func copy(_ item: ClipboardHistory.Item) {
        pasteboard.clearContents()
        pasteboard.setString(item.text, forType: .string)
    }

    func clear() { history.clear() }

    private func take() {
        // Пометки читаются раньше текста: секретное не берём в руки вовсе.
        guard !ClipboardHistory.isSecret(types: (pasteboard.types ?? []).map(\.rawValue)),
              let text = pasteboard.string(forType: .string) else { return }
        history.add(text, time: Date().timeIntervalSince1970)
    }
}
