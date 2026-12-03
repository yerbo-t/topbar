import CoreGraphics

/// Место в строке меню macOS 27: окон отдельных значков там нет, рамки берутся из дерева «Универсального доступа»
/// процесса, который рисует строку.
public enum MenuBarSpace {
    /// От выреза до первого значка (или до «); nil — правее выреза ничего не видно. Значки, не поместившиеся в строку,
    /// система кладёт стопкой на свою «: задевающее её значком на экране не считается.
    public static func freeRightOfNotch(items: [CGRect], overflowButton: CGRect?, notchRight: Double) -> Double? {
        let onBar = items.filter { frame in
            frame.width > 2 && !(overflowButton.map { frame.minX < $0.maxX && frame.maxX > $0.minX } ?? false)
        } + (overflowButton.map { [$0] } ?? [])
        guard let first = onBar.map({ Double($0.minX) }).filter({ $0 >= notchRight - 1 }).min() else { return nil }
        return max(0, first - notchRight)
    }
}
