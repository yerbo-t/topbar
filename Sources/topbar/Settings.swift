import Foundation

enum Settings {
    private static let soundKey = "soundEnabled"
    private static let hiderKey = "hidesMenuBarIcons"
    private static let playerKey = "playerEnabled"
    private static let setupGuideKey = "setupGuideShown"

    static var soundEnabled: Bool {
        get { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: soundKey) }
    }

    /// Кнопка сворачивания значков строки меню включена.
    static var hidesMenuBarIcons: Bool {
        get { UserDefaults.standard.object(forKey: hiderKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: hiderKey) }
    }

    /// Окно «Настройка и подсказки» уже показывалось само (при первом запуске).
    static var setupGuideShown: Bool {
        get { UserDefaults.standard.bool(forKey: setupGuideKey) }
        set { UserDefaults.standard.set(newValue, forKey: setupGuideKey) }
    }

    /// Когда окно настройки открылось само в последний раз (секунды с эпохи); 0 — ни разу.
    static var setupGuideAutoOpenedAt: Double {
        get { UserDefaults.standard.double(forKey: "setupGuideAutoOpenedAt") }
        set { UserDefaults.standard.set(newValue, forKey: "setupGuideAutoOpenedAt") }
    }

    /// На острове показываются закреплённые значки строки меню.
    static var showsPinnedRow: Bool {
        get { UserDefaults.standard.object(forKey: "showsPinnedRow") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showsPinnedRow") }
    }

    /// Включён режим «не спать с закрытой крышкой»; после перезапуска приложения он ставится снова.
    static var keepsAwakeWithLidClosed: Bool {
        get { UserDefaults.standard.bool(forKey: "keepsAwakeWithLidClosed") }
        set { UserDefaults.standard.set(newValue, forKey: "keepsAwakeWithLidClosed") }
    }

    /// Вести историю буфера обмена для вкладки «Буфер».
    static var keepsClipboard: Bool {
        get { UserDefaults.standard.bool(forKey: "keepsClipboard") }
        set { UserDefaults.standard.set(newValue, forKey: "keepsClipboard") }
    }

    /// Владелец согласился отправлять название и исполнителя за текстом песни в lrclib.net и lyrics.ovh. Ключ новый: прежнее согласие
    /// было только на первую.
    static var allowsLyrics: Bool {
        get { UserDefaults.standard.bool(forKey: "allowsLyricsSources") }
        set { UserDefaults.standard.set(newValue, forKey: "allowsLyricsSources") }
    }

    /// Вкладка левой панели острова, выбранная владельцем (`IslandTab`); nil — ещё не выбирал.
    static var islandTab: String? {
        get { UserDefaults.standard.string(forKey: "islandTab") }
        set { UserDefaults.standard.set(newValue, forKey: "islandTab") }
    }

    /// Плеер («Сейчас играет») показывается на острове.
    static var playerEnabled: Bool {
        get { UserDefaults.standard.object(forKey: playerKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: playerKey) }
    }
}
