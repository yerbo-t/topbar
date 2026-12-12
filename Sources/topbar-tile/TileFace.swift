import AppKit
import ImageIO
import TopbarCore
import UniformTypeIdentifiers

/// Что нарисовано на значке. Вид — «как родные macOS»: предмет на светлой или тёмной плашке, смотря какие значки у владельца.
/// Рисунок размечен на поле 128 на 128, начало слева внизу.
@MainActor
struct TileFace {
    let model: TileModel
    let isDark: Bool

    static let side: CGFloat = 128
    /// Поля как у значков macOS, чтобы не выглядеть крупнее соседей.
    private static let box = NSRect(x: 14, y: 14, width: 100, height: 100)
    private static let center = NSPoint(x: 64, y: 64)

    func draw(in bounds: NSRect) {
        let scale = min(bounds.width, bounds.height) / Self.side
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: bounds.midX - Self.side * scale / 2, yBy: bounds.midY - Self.side * scale / 2)
        transform.scale(by: scale)
        transform.concat()
        NSBezierPath(roundedRect: Self.box, xRadius: 23, yRadius: 23).addClip()
        switch model.config.kind {
        case .timer: timer()
        case .group: group()
        case .profile: profile()
        case .claude: claude()
        case .limits: limits()
        case .music: music()
        case .events: events()
        case .weather: weather()
        case .command: command()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: значки

    private func timer() {
        plate(light: ("#fdfdfd", "#e2e3e7"), dark: ("#313135", "#17171a"))
        let timer = model.timer, now = model.now
        let ink = isDark ? NSColor.white : color("#17181b")
        let orange = color("#ff8f1f")
        for index in 0..<12 {
            let angle = CGFloat(index) * .pi / 6
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: 64 + 39 * sin(angle), y: 64 + 39 * cos(angle)))
            tick.line(to: NSPoint(x: 64 + 44 * sin(angle), y: 64 + 44 * cos(angle)))
            tick.lineWidth = 2.5
            tick.lineCapStyle = .round
            (isDark ? color("#6b6d75") : color("#a3a5ae")).setStroke()
            tick.stroke()
        }
        let track = isDark ? color("#45464c") : color("#d5d7dd")
        switch timer.state {
        case .idle:
            ring(radius: 33, width: 8, part: 0, color: orange, track: track)
            symbol("timer", in: NSRect(x: 47, y: 47, width: 34, height: 34), color: ink)
        case .finished:
            ring(radius: 33, width: 8, part: 1, color: color("#e5392f"), track: track)
            text("0:00", size: 18, weight: .bold, color: color("#e5392f"), at: Self.center, width: 50)
        default:
            // У таймера кольцо убывает, у секундомера проходит круг за минуту.
            let seconds = timer.duration > 0 ? 1 - timer.progress(now: now) : model.stopwatchTurn
            ring(radius: 33, width: 8, part: seconds, color: orange.withAlphaComponent(timer.isPaused ? 0.45 : 1), track: track)
            text(timer.text(now: now), size: 18, weight: .bold, color: ink.withAlphaComponent(timer.isPaused ? 0.5 : 1), at: Self.center, width: 50)
        }
    }

    private func profile() {
        plate(light: ("#fdfdfd", "#dfe1e7"), dark: ("#313135", "#17171a"))
        let profiles = model.state.profiles, active = model.state.activeProfile
        let accent = color(active?.color ?? "#2f6fe4")
        accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: 30, y: 52, width: 68, height: 46), xRadius: 14, yRadius: 14).fill()
        if let letter = active?.name.trimmingCharacters(in: .whitespaces).first {
            text(String(letter).uppercased(), size: 32, weight: .bold, color: .white, at: NSPoint(x: 64, y: 75), width: 60)
        } else {
            symbol("square.grid.2x2.fill", in: NSRect(x: 50, y: 61, width: 28, height: 28), color: .white)
        }
        let index = profiles.firstIndex { $0.id == active?.id } ?? 0
        let count = min(max(profiles.count, 1), 4)
        for dot in 0..<count {
            (dot == index % count ? accent : color(isDark ? "#5a5c64" : "#b3b5bd")).setFill()
            NSBezierPath(roundedRect: NSRect(x: 64 - CGFloat(count) * 11 + CGFloat(dot) * 22 + 3, y: 26, width: 16, height: 16), xRadius: 5, yRadius: 5).fill()
        }
    }

    private func claude() {
        plate(light: ("#ffffff", "#e6e7eb"), dark: ("#3c3f4a", "#1b1d24"))
        guard let (state, count) = model.state.urgent else {
            return symbol("sparkle", in: NSRect(x: 42, y: 42, width: 44, height: 44), color: color(isDark ? "#8e919b" : "#8a8d96"))
        }
        let fill = switch state {
        case .waitingPermission: "#ff9f0a"
        case .done: "#46c777"
        case .working: "#4c9dff"
        case .idle: isDark ? "#777a84" : "#9b9ea8"
        }
        if let pulse = model.pulse {
            let radius = 30 + 18 * pulse
            let halo = NSBezierPath(ovalIn: NSRect(x: 64 - radius, y: 64 - radius, width: radius * 2, height: radius * 2))
            halo.lineWidth = 4
            color(fill).withAlphaComponent(0.9 * (1 - pulse)).setStroke()
            halo.stroke()
        }
        color(fill).setFill()
        NSBezierPath(ovalIn: NSRect(x: 35, y: 35, width: 58, height: 58)).fill()
        text("\(count)", size: 36, weight: .bold, color: state == .idle ? .white : color("#101114"), at: Self.center, width: 48)
    }

    private func limits() {
        plate(light: ("#ffffff", "#e6e7eb"), dark: ("#3c3f4a", "#1b1d24"))
        let ink = isDark ? NSColor.white : color("#17181b")
        let track = isDark ? NSColor.white.withAlphaComponent(0.14) : color("#d5d7dd")
        guard let window = model.state.limits?.fiveHour ?? model.state.limits?.sevenDay else {
            ring(radius: 37, width: 8, part: 0, color: ink, track: track)
            return text("—", size: 25, weight: .semibold, color: ink, at: Self.center, width: 56)
        }
        let fill = switch window.level {
        case .normal: "#46c777"
        case .high: "#ff9f0a"
        case .critical: "#ff453a"
        }
        ring(radius: 37, width: 8, part: min(1, model.shownLimit / 100), color: color(fill), track: track)
        text(window.percentText, size: 25, weight: .semibold, color: ink, at: Self.center, width: 58)
    }

    private func music() {
        guard let music = model.state.music else {
            plate(light: ("#ffffff", "#e6e7eb"), dark: ("#313135", "#17171a"))
            return symbol("music.note", in: NSRect(x: 41, y: 40, width: 46, height: 48), color: color("#ff4f6d"))
        }
        if let cover = model.artwork {
            // Обложка бывает не квадратной: берётся середина.
            let side = min(cover.size.width, cover.size.height)
            cover.draw(in: Self.box, from: NSRect(x: (cover.size.width - side) / 2, y: (cover.size.height - side) / 2, width: side, height: side),
                       operation: .sourceOver, fraction: music.isPlaying ? 1 : 0.55)
        } else {
            plate(light: ("#ff8da1", "#c22f5f"), dark: ("#8a3a73", "#4a2160"))
            symbol("music.note", in: NSRect(x: 44, y: 46, width: 40, height: 42), color: .white)
        }
        NSGradient(starting: NSColor.black.withAlphaComponent(0.6), ending: .clear)?.draw(in: NSRect(x: 14, y: 14, width: 100, height: 44), angle: 90)
        NSColor.white.setFill()
        if music.isPlaying {
            for (index, level) in model.bars.enumerated() {
                NSBezierPath(roundedRect: NSRect(x: 28 + CGFloat(index) * 11, y: 24, width: 7, height: 8 + 18 * level), xRadius: 3.5, yRadius: 3.5).fill()
            }
        } else {
            for x in [28.0, 40] { NSBezierPath(roundedRect: NSRect(x: x, y: 24, width: 8, height: 24), xRadius: 2.5, yRadius: 2.5).fill() }
        }
    }

    /// Ближайшее событие: полоса цвета календаря со словом и крупно — минуты или время.
    private func events() {
        plate(light: ("#ffffff", "#e9eaee"), dark: ("#313135", "#17171a"))
        let ink = isDark ? NSColor.white : color("#17181b")
        let now = Date(timeIntervalSince1970: model.now)
        guard let agenda = model.state.agenda, agenda.access == .granted else {
            band("#ff3b30", "календарь")
            return symbol("calendar.badge.plus", in: NSRect(x: 42, y: 26, width: 44, height: 44), color: ink)
        }
        guard let next = DockAgenda.next(agenda.events, now: now, calendar: .current) else {
            band("#8e8e93", "неделя")
            return text("пусто", size: 24, weight: .semibold, color: ink.withAlphaComponent(0.55), at: NSPoint(x: 64, y: 48), width: 84)
        }
        let words = DockAgenda.badge(next, now: now, calendar: .current, locale: Self.locale)
        band(next.color ?? "#ff3b30", words.note)
        text(words.main, size: words.main.count <= 2 ? 46 : 30, weight: .bold, color: ink, at: NSPoint(x: 64, y: 50), width: 88)
    }

    /// Верхняя полоса плашки, как у «Календаря»: тёмный текст на светлом цвете был бы неразборчив, поэтому цвет притемняется.
    private func band(_ hex: String, _ word: String) {
        let fill = (TileColor(hex: hex) ?? TileColor(red: 1, green: 0.23, blue: 0.19)).darkened()
        NSColor(srgbRed: fill.red, green: fill.green, blue: fill.blue, alpha: 1).setFill()
        NSRect(x: 14, y: 82, width: 100, height: 32).fill()
        text(word, size: 17, weight: .semibold, color: .white, at: NSPoint(x: 64, y: 98), width: 84)
    }

    /// Небо цветом плашки, сверху погода значком, снизу градусы. Пока идёт движение — дождь, снег или облака плывут.
    private func weather() {
        guard let weather = model.state.weather else {
            plate(light: ("#6cb6f5", "#2f7fd6"), dark: ("#2d5a8f", "#152c4d"))
            symbol("cloud.sun.fill", in: NSRect(x: 38, y: 52, width: 52, height: 44), multicolor: true)
            return text("город?", size: 20, weight: .semibold, color: .white, at: NSPoint(x: 64, y: 34), width: 84)
        }
        guard let report = weather.report else {
            plate(light: ("#9aa6b5", "#66717f"), dark: ("#4a525c", "#23282e"))
            symbol("cloud.fill", in: NSRect(x: 40, y: 52, width: 48, height: 40), color: .white)
            return text(weather.isFailing ? "нет связи" : "—", size: 18, weight: .semibold, color: .white, at: NSPoint(x: 64, y: 34), width: 88)
        }
        let sky = Sky(code: report.code, isDay: report.isDay)
        plate(light: sky.light, dark: sky.dark)
        let phase = model.weatherPhase
        // Облака и солнце чуть покачиваются, осадки падают под значком.
        let sway = phase.map { 3 * sin($0 * 1.6) } ?? 0
        symbol(WeatherCondition(code: report.code, isDay: report.isDay).symbol, in: NSRect(x: 38 + sway, y: 54, width: 52, height: 46), multicolor: true)
        if let phase, sky.fall != .none { fall(sky.fall, phase: phase) }
        text(WeatherReport.degrees(report.temperature), size: 34, weight: .semibold, color: .white, at: NSPoint(x: 64, y: 34), width: 88)
    }

    /// Свой виджет: плашка его цвета, ответ команды крупно, вторая строка мелко. Ошибка — прежний ответ бледнее и красная метка.
    private func command() {
        let base = TileColor(hex: model.config.color ?? "") ?? TileColor(red: 0.18, green: 0.44, blue: 0.89)
        NSGradient(starting: NSColor(srgbRed: base.red, green: base.green, blue: base.blue, alpha: 1),
                   ending: { let dark = base.darkened(); return NSColor(srgbRed: dark.red, green: dark.green, blue: dark.blue, alpha: 1) }())?
            .draw(in: Self.box, angle: -90)
        let result = model.command
        guard let result, result.time != nil || result.failure != nil else {
            return symbol("terminal", in: NSRect(x: 42, y: 44, width: 44, height: 40), color: NSColor.white.withAlphaComponent(0.85))
        }
        let face = CommandOutput.face(result.lines)
        let isStale = result.failure != nil
        let ink = NSColor.white.withAlphaComponent(isStale ? 0.55 : 1)
        text(face.main, size: 40, weight: .bold, color: ink, at: NSPoint(x: 64, y: face.note == nil ? 64 : 72), width: 88)
        if let note = face.note { text(note, size: 16, weight: .medium, color: ink.withAlphaComponent(isStale ? 0.45 : 0.8), at: NSPoint(x: 64, y: 38), width: 88) }
        if isStale {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: 88, y: 88, width: 20, height: 20)).fill()
            color("#ff3b30").setFill()
            NSBezierPath(ovalIn: NSRect(x: 91, y: 91, width: 14, height: 14)).fill()
        }
    }

    private func fall(_ kind: Sky.Fall, phase: Double) {
        NSColor.white.withAlphaComponent(0.75).set()
        for drop in 0..<7 {
            let x = 24 + CGFloat(drop) * 13 + CGFloat(drop % 2) * 4
            let speed = kind == .snow ? 14.0 : 46.0
            // Каждая капля со своим сдвигом, чтобы не падали строем.
            let y = 96 - CGFloat((phase * speed + Double(drop) * 11).truncatingRemainder(dividingBy: 76))
            if kind == .snow {
                NSBezierPath(ovalIn: NSRect(x: x + CGFloat(2 * sin(phase * 2 + Double(drop))), y: y, width: 4.5, height: 4.5)).fill()
            } else {
                let streak = NSBezierPath()
                streak.move(to: NSPoint(x: x, y: y))
                streak.line(to: NSPoint(x: x - 2.5, y: y - 9))
                streak.lineWidth = 2.2
                streak.lineCapStyle = .round
                streak.stroke()
            }
        }
    }

    private static let locale = Locale(identifier: "ru_RU")

    /// Значки первых четырёх приложений группы, два на два.
    private func group() {
        plate(light: ("#eceef2", "#cdd2db"), dark: ("#3f4046", "#202125"))
        for (index, app) in model.config.apps.prefix(4).enumerated() {
            let frame = NSRect(x: 21 + CGFloat(index % 2) * 43, y: 64 - CGFloat(index / 2) * 43, width: 43, height: 43)
            NSWorkspace.shared.icon(forFile: app.path).draw(in: frame)
        }
    }

    // MARK: кисти

    private func plate(light: (String, String), dark: (String, String)) {
        let pair = isDark ? dark : light
        NSGradient(starting: color(pair.0), ending: color(pair.1))?.draw(in: Self.box, angle: -90)
    }

    private func color(_ hex: String) -> NSColor {
        guard let c = TileColor(hex: hex) else { return .gray }
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    /// Кольцо от верхней точки по часовой стрелке.
    private func ring(radius: CGFloat, width: CGFloat, part: Double, color: NSColor, track: NSColor) {
        let full = NSBezierPath()
        full.appendArc(withCenter: Self.center, radius: radius, startAngle: 0, endAngle: 360)
        full.lineWidth = width
        track.setStroke()
        full.stroke()
        guard part > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(withCenter: Self.center, radius: radius, startAngle: 90, endAngle: 90 - 360 * min(part, 0.9999), clockwise: true)
        arc.lineWidth = width
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }

    private func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, at center: NSPoint, width: CGFloat) {
        var size = size
        var attributes: [NSAttributedString.Key: Any] = [:]
        var measured = NSSize.zero
        repeat {
            attributes = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: color]
            measured = (string as NSString).size(withAttributes: attributes)
            size -= 1
        } while measured.width > width && size > 7
        (string as NSString).draw(at: NSPoint(x: center.x - measured.width / 2, y: center.y - measured.height / 2), withAttributes: attributes)
    }

    private func symbol(_ name: String, in box: NSRect, color: NSColor = .white, multicolor: Bool = false) {
        let configuration = NSImage.SymbolConfiguration(pointSize: box.height, weight: .medium)
            .applying(multicolor ? .preferringMulticolor() : NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
    }
}

/// Запись рисунка в файл: значок пакета и снимки для проверки вида.
extension TileFace {
    func write(to path: String, side: Int, as type: UTType) -> Bool {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = bitmap.cgImage,
              let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }
}
