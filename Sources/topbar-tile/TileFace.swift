import AppKit
import ImageIO
import TopbarCore
import UniformTypeIdentifiers

/// Что нарисовано на значке.
enum TileFace {
    /// Поля как у значков macOS, чтобы не выглядеть крупнее соседей.
    private static func plate(in bounds: NSRect, top: String, bottom: String) -> NSRect {
        let side = min(bounds.width, bounds.height)
        let box = bounds.insetBy(dx: side * 0.1, dy: side * 0.1)
        let shape = NSBezierPath(roundedRect: box, xRadius: side * 0.18, yRadius: side * 0.18)
        NSGradient(starting: color(top), ending: color(bottom))?.draw(in: shape, angle: -70)
        return box
    }

    private static func color(_ hex: String) -> NSColor {
        guard let c = TileColor(hex: hex) else { return .gray }
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    static func drawTimer(_ timer: DockTimer, now: Double, in bounds: NSRect) {
        let colors = switch timer.state {
        case .idle: ("#3d3d3f", "#1f1f21")
        case .finished: ("#b32417", "#75170f")
        default: ("#a14d00", "#693200")
        }
        let box = plate(in: bounds, top: colors.0, bottom: colors.1)
        let side = min(bounds.width, bounds.height)
        if timer.state == .idle {
            symbol("timer", in: box.insetBy(dx: box.width * 0.2, dy: box.height * 0.2))
            return
        }
        let text = timer.state == .finished ? "Время" : timer.text(now: now)
        var size = side * 0.24
        var attributes: [NSAttributedString.Key: Any] = [:]
        repeat {
            attributes = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
                          .foregroundColor: NSColor.white.withAlphaComponent(timer.isPaused ? 0.55 : 1)]
            size -= 1
        } while (text as NSString).size(withAttributes: attributes).width > box.width * 0.9 && size > 6
        let measured = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: box.midX - measured.width / 2, y: box.midY - measured.height / 2), withAttributes: attributes)
        let progress = timer.progress(now: now)
        guard progress > 0, timer.state != .finished else { return }
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: box.minX + side * 0.1, y: box.minY + side * 0.1,
                                         width: (box.width - side * 0.2) * progress, height: side * 0.035),
                     xRadius: side * 0.017, yRadius: side * 0.017).fill()
    }

    /// Значки первых четырёх приложений группы, два на два.
    static func drawGroup(_ apps: [DockApp], in bounds: NSRect) {
        let box = plate(in: bounds, top: "#4a4a4f", bottom: "#242427")
        let inner = box.insetBy(dx: box.width * 0.09, dy: box.height * 0.09)
        let cell = inner.width / 2
        for (index, app) in apps.prefix(4).enumerated() {
            let frame = NSRect(x: inner.minX + CGFloat(index % 2) * cell, y: inner.maxY - CGFloat(index / 2 + 1) * cell, width: cell, height: cell)
            NSWorkspace.shared.icon(forFile: app.path).draw(in: frame.insetBy(dx: cell * 0.04, dy: cell * 0.04))
        }
    }

    private static func symbol(_ name: String, in box: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: box.height, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
    }

    static func writeIcon(_ config: SystemDockTileConfig, to path: String) -> Bool {
        let side = 512
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let bounds = NSRect(x: 0, y: 0, width: side, height: side)
        switch config.kind {
        case .timer: drawTimer(DockTimer(), now: 0, in: bounds)
        case .group: drawGroup(config.apps, in: bounds)
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let image = bitmap.cgImage,
              let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.icns.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }
}
