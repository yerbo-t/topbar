import Foundation

/// Цвет подложки виджета в Dock: берётся из содержимого (обложка, календарь) и притемняется так, чтобы белый текст читался.
public struct TileColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    /// С запасом над 4,5: вторая строка на плитке полупрозрачная.
    public static let readableContrast: Double = 6.5

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 0xff) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    public var contrastWithWhite: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) + 0.05)
    }

    public func scaled(_ factor: Double) -> TileColor {
        TileColor(red: red * factor, green: green * factor, blue: blue * factor)
    }

    public func darkened() -> TileColor {
        var color = self
        while color.contrastWithWhite < Self.readableContrast { color = color.scaled(0.95) }
        return color
    }

    /// Главный цвет картинки: чем насыщеннее точка, тем больше её вес, иначе серые поля обложки забивают цвет.
    public static func accent(of pixels: [TileColor]) -> TileColor? {
        guard !pixels.isEmpty else { return nil }
        func chroma(_ color: TileColor) -> Double { max(color.red, color.green, color.blue) - min(color.red, color.green, color.blue) }
        let colorful = pixels.reduce(0) { $0 + chroma($1) } > 0.05 * Double(pixels.count)
        var sum = TileColor(red: 0, green: 0, blue: 0), total = 0.0
        for pixel in pixels {
            let weight = colorful ? pow(chroma(pixel), 2) : 1
            sum = TileColor(red: sum.red + pixel.red * weight, green: sum.green + pixel.green * weight, blue: sum.blue + pixel.blue * weight)
            total += weight
        }
        return sum.scaled(1 / total)
    }
}
