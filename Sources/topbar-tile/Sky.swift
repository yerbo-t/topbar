import TopbarCore

/// Плашка погоды по коду WMO: цвет неба днём и ночью и что падает сверху.
struct Sky {
    enum Fall { case none, rain, snow }

    let light: (String, String)
    let dark: (String, String)
    let fall: Fall

    init(code: Int, isDay: Bool) {
        switch code {
        case 0, 1, 2:
            light = isDay ? ("#6cb6f5", "#2f7fd6") : ("#3a4a8a", "#141a3a")
            dark = isDay ? ("#2d5a8f", "#152c4d") : ("#262f5c", "#0b0f24")
            fall = .none
        case 71...77, 85, 86:
            light = ("#a9bfd6", "#6b86a6")
            dark = ("#4a5d74", "#1f2a38")
            fall = .snow
        case 51...67, 80...82, 95...99:
            light = ("#7d8fa6", "#4a5a70")
            dark = ("#3c4656", "#1a1f28")
            fall = .rain
        default:
            light = ("#9aa6b5", "#66717f")
            dark = ("#4a525c", "#23282e")
            fall = .none
        }
    }
}
