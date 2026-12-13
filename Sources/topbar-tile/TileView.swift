import AppKit

/// Рисунок значка в Dock.
final class TileView: NSView {
    private let model: TileModel

    init(model: TileModel) {
        self.model = model
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        TileFace(model: model, isDark: TileLook.isDark).draw(in: bounds)
    }
}

/// Какие у владельца значки: macOS рисует их светлыми или тёмными по отдельной настройке.
enum TileLook {
    static var isDark: Bool {
        let defaults = UserDefaults.standard
        // «RegularDark», «ClearDark», «RegularAutomatic»…; настройки нет — светлые.
        let theme = defaults.string(forKey: "AppleIconAppearanceTheme") ?? ""
        if theme.hasSuffix("Dark") { return true }
        return theme.hasSuffix("Automatic") && defaults.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}
