import Foundation

/// Вид своего Dock. Сохранённое прежней версией или испорченное читается: чего нет — берётся по умолчанию, лишнее обрезается.
public struct DockStyle: Codable, Equatable, Sendable {
    public static let iconSizes: ClosedRange<Double> = 32...96
    public static let spacings: ClosedRange<Double> = 0...24
    public static let cornerRadii: ClosedRange<Double> = 0...36
    public static let opacities: ClosedRange<Double> = 0.1...1

    public var iconSize: Double = 52
    public var spacing: Double = 6
    public var cornerRadius: Double = 22
    public var opacity: Double = 0.7
    /// Цвет подложки, «#rrggbb».
    public var tint = "#1c1c1e"
    /// Стекло, как у системного Dock; выключенное — подложка своего цвета и плотности.
    public var isGlass = true
    public var isAlwaysVisible = false
    /// Музыка одним значком-обложкой; кнопки и ход трека — в окошке по щелчку.
    public var isMusicNarrow = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockStyle()
        func number(_ key: CodingKeys, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
            let value = (try? values.decode(Double.self, forKey: key)) ?? fallback
            return min(max(value, range.lowerBound), range.upperBound)
        }
        iconSize = number(.iconSize, defaults.iconSize, Self.iconSizes)
        spacing = number(.spacing, defaults.spacing, Self.spacings)
        cornerRadius = number(.cornerRadius, defaults.cornerRadius, Self.cornerRadii)
        opacity = number(.opacity, defaults.opacity, Self.opacities)
        let color = (try? values.decode(String.self, forKey: .tint)) ?? defaults.tint
        tint = Self.rgb(color) == nil ? defaults.tint : color
        isGlass = (try? values.decode(Bool.self, forKey: .isGlass)) ?? defaults.isGlass
        isAlwaysVisible = (try? values.decode(Bool.self, forKey: .isAlwaysVisible)) ?? defaults.isAlwaysVisible
        isMusicNarrow = (try? values.decode(Bool.self, forKey: .isMusicNarrow)) ?? defaults.isMusicNarrow
    }

    /// Составляющие цвета 0…1; nil — не «#rrggbb».
    public static func rgb(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double(value >> 16 & 0xff) / 255, Double(value >> 8 & 0xff) / 255, Double(value & 0xff) / 255)
    }
}
