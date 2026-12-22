import Foundation

/// Вкладка сессии в терминале: строка, по которой терминал узнаёт её в AppleScript. У cmux это UUID поверхности из окружения
/// сессии (`tty` в его словаре нет), у остальных — устройство `/dev/ttysNNN`. Значение подставляется в скрипт, поэтому
/// ничего, кроме UUID или букв и цифр tty, отсюда не выходит.
public enum TerminalTab {
    /// Переменная окружения cmux с UUID панели.
    public static let cmuxSurfaceHint = "CMUX_SURFACE_ID"

    /// Ключ вкладки сессии в этом терминале; nil — вкладку не узнать.
    public static func key(for session: Session, bundleId: String) -> String? {
        if bundleId == TerminalHost.cmux {
            return session.hints[cmuxSurfaceHint].flatMap { UUID(uuidString: $0)?.uuidString }
        }
        let name = (session.tty ?? "").filter { $0.isLetter || $0.isNumber }
        return name.isEmpty ? nil : "/dev/" + name
    }
}
