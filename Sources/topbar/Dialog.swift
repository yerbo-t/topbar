import AppKit

/// Вопросы и сообщения программы. Когда окно программы или настройки на виду — листом на нём: программа не встаёт,
/// остров и Dock живут дальше. Отдельное окно `runModal`, поднятое щелчком по переключателю, на macOS 27 не оказалось
/// ни на одном столе: программа ждала ответа, которого негде было дать.
@MainActor
enum Dialog {
    /// Метка окон, на которых можно открыть лист.
    static let hostId = NSUserInterfaceItemIdentifier("topbar.dialogHost")

    static func show(_ alert: NSAlert, then: @escaping @MainActor (NSApplication.ModalResponse) -> Void = { _ in }) {
        present(sheet: { alert.beginSheetModal(for: $0, completionHandler: $1) }, modal: { alert.runModal() }, then: then)
    }

    static func pick(_ panel: NSOpenPanel, then: @escaping @MainActor ([URL]) -> Void) {
        present(sheet: { panel.beginSheetModal(for: $0, completionHandler: $1) }, modal: { panel.runModal() }) { response in
            if response == .OK { then(panel.urls) }
        }
    }

    private static func present(sheet: (NSWindow, @escaping (NSApplication.ModalResponse) -> Void) -> Void,
                                modal: @escaping @MainActor () -> NSApplication.ModalResponse,
                                then: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let hosts = NSApp.windows.filter { $0.identifier == hostId && $0.isVisible && $0.isOnActiveSpace }
        guard let host = hosts.first(where: \.isKeyWindow) ?? hosts.first else {
            // Без своего окна на виду — отдельным окном, но уже после щелчка, который его вызвал.
            DispatchQueue.main.async { then(modal()) }
            return
        }
        // Второй вопрос поверх открытого не копим: каждый считает разницу от файла, каким он был при открытии.
        guard host.attachedSheet == nil else { return NSSound.beep() }
        host.makeKeyAndOrderFront(nil)
        sheet(host) { response in
            MainActor.assumeIsolated {
                // Лист ещё висит, пока идёт ответ на него: без этого сообщение об ошибке из ответа пропало бы под проверкой выше.
                host.attachedSheet?.orderOut(nil)
                then(response)
            }
        }
    }
}
