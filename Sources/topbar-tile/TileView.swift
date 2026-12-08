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
        switch model.config.kind {
        case .timer: TileFace.drawTimer(model.timer, now: model.now, in: bounds)
        case .group: TileFace.drawGroup(model.config.apps, in: bounds)
        }
    }
}
