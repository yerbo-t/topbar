import AppKit
import Carbon.HIToolbox

/// ⌃⌥ и цифра — профиль Dock по порядку. Через Carbon: разрешений не нужно, клавиши видны и под чужой программой.
@MainActor
final class ProfileHotKeys {
    var onPress: (Int) -> Void = { _ in }
    private var keys: [EventHotKeyRef] = []
    /// Сколько просили в прошлый раз: занятое другой программой не пробуем заново на каждую правку.
    private var asked = 0
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x7462_646b // «tbdk»
    private static let codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    /// Carbon зовёт обработчик без контекста Swift: держим единственный экземпляр.
    private static weak var current: ProfileHotKeys?

    /// `count` — сколько профилей получают сочетание; 0 — ни одного.
    func set(count: Int) {
        let wanted = min(count, Self.codes.count)
        guard wanted != asked else { return }
        asked = wanted
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
        guard wanted > 0 else { return }
        installHandler()
        for digit in 1...wanted {
            var key: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(Self.codes[digit - 1]), UInt32(controlKey | optionKey),
                                             EventHotKeyID(signature: Self.signature, id: UInt32(digit)), GetApplicationEventTarget(), 0, &key)
            if status == noErr, let key { keys.append(key) } else { NSLog("topbar: ⌃⌥%d занято другой программой (%d)", digit, status) }
        }
    }

    private func installHandler() {
        Self.current = self
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == ProfileHotKeys.signature else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { ProfileHotKeys.current?.onPress(Int(id.id)) }
            return noErr
        }, 1, &type, nil, &handler)
    }
}
