import CoreGraphics

/// «Указатель на острове» по его положению, а не по наведению на фигуру. Оболочка раз в 0,1 с сообщает, где указатель
/// и какие рамки сейчас считаются островом; наружу уходит только смена «на острове / не на острове».
///
/// Наведение SwiftUI под неподвижным указателем врёт (замер 2026-12-10): пока фигура съезжается, оно несколько раз
/// приходит и уходит — клик по полосе у выреза сворачивал список, и тот сразу раскрывался снова, — а после «Свернуть»
/// первое наведение на ухо не приходило вовсе.
public struct IslandHover {
    /// Что сообщено в последний раз. Между видами острова не сбрасывается: остров, свернувшийся под стоящим указателем,
    /// не «наводится» заново и сам не раскрывается, пока указатель не уйдёт и не вернётся.
    public private(set) var isInside = false

    public init() {}

    /// Остров только что появился: указатель, под которым он возник, наведением не считается.
    public mutating func appeared(frames: [CGRect], pointer: CGPoint) {
        isInside = Self.isOnIsland(frames, pointer)
    }

    /// Очередной замер. Возвращает новое значение, если оно сменилось, иначе `nil`.
    public mutating func sample(frames: [CGRect], pointer: CGPoint) -> Bool? {
        let inside = Self.isOnIsland(frames, pointer)
        guard inside != isInside else { return nil }
        isInside = inside
        return inside
    }

    /// У самого верхнего края экрана указатель сообщает высоту, равную верху рамки, а рамка её не включает: 2 пт запаса.
    private static func isOnIsland(_ frames: [CGRect], _ pointer: CGPoint) -> Bool {
        frames.contains { $0.insetBy(dx: 0, dy: -2).contains(pointer) }
    }
}
