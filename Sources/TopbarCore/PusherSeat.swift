import CoreGraphics

/// С macOS 27 место значка система берёт у приложения только для имени, которого ещё не знает, и меряет его суммой ширин
/// значков правее. Отсюда способ поставить выталкиватель впритык к знаку: новое имя и такая сумма.
public enum PusherSeat {
    /// `others` — рамки чужих значков строки; сумма ширин тех, что правее знака, и есть место «сразу левее знака». Добавка
    /// разводит выталкиватель с самим знаком (замер 27.2.1: значение чуть ниже значения знака встаёт левее него).
    public static func seed(others: [CGRect], controlMinX: Double) -> Double {
        others.filter { Double($0.minX) > controlMinX + 1 }.reduce(0) { $0 + Double($1.width) } + 0.25
    }

    /// Есть ли черте место между системной « и знаком. Нет — строка переполнена: пересаженный выталкиватель сам ушёл бы в «.
    public static func hasRoom(controlMinX: Double, overflow: CGRect?, dividerWidth: Double) -> Bool {
        guard let overflow else { return true }
        return controlMinX - Double(overflow.maxX) >= dividerWidth
    }

    /// Выталкиватель встал не туда (`gap` — от его правого края до левого края знака): слишком далеко — ближе на этот зазор,
    /// оказался правее знака — дальше на ширину знака. Нужно, когда помнимые системой места отстали от строки.
    public static func corrected(_ seed: Double, gap: Double, controlWidth: Double) -> Double {
        gap > 0 ? seed - gap : seed + controlWidth
    }
}
