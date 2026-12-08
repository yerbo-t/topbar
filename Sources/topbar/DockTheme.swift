import AppKit
import SwiftUI
import TopbarCore

/// Вид «цвет по содержимому»: у каждого виджета подложка своего цвета, кнопки в окошках — того же.
enum DockTheme {
    static let timer = TileColor(red: 0.631, green: 0.302, blue: 0.0)        // #a14d00
    static let timerBright = Color(red: 1.0, green: 0.561, blue: 0.122)      // #ff8f1f
    static let timerInk = Color(red: 0.106, green: 0.047, blue: 0.0)         // #1b0c00
    static let finished = TileColor(red: 0.70, green: 0.14, blue: 0.09)      // #b32318
    /// Музыка без обложки.
    static let music = TileColor(red: 0.47, green: 0.18, blue: 0.45)
    static let paper = Color(red: 0.957, green: 0.957, blue: 0.965)          // #f4f4f6
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.067)
    /// Ячейка без своего цвета: нет событий, нет доступа.
    static let plain = Color.white.opacity(0.14)

    static func color(_ tile: TileColor) -> Color { Color(red: tile.red, green: tile.green, blue: tile.blue) }

    static func gradient(_ tile: TileColor) -> LinearGradient {
        LinearGradient(colors: [color(tile), color(tile.scaled(0.65))], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Главный цвет обложки: картинка сжимается до 16×16 точек, считает ядро.
    static func accent(of image: NSImage) -> TileColor? {
        let side = 16
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = stride(from: 0, to: bytes.count, by: 4).compactMap { i -> TileColor? in
            guard bytes[i + 3] > 127 else { return nil }
            return TileColor(red: Double(bytes[i]) / 255, green: Double(bytes[i + 1]) / 255, blue: Double(bytes[i + 2]) / 255)
        }
        return TileColor.accent(of: pixels)
    }
}

/// Кнопка в окошке виджета.
struct DockChipStyle: ButtonStyle {
    var fill = Color.white.opacity(0.14)
    var ink = Color.white
    /// Растянуть на всю отведённую ширину.
    var isWide = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(ink).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: isWide ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill))
            .brightness(configuration.isPressed ? -0.15 : 0)
            .contentShape(Rectangle())
    }
}
