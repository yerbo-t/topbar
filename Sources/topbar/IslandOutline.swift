import SwiftUI
import TopbarCore

/// Чёрная фигура острова как форма SwiftUI. Координаты фигуры — от угла экрана, поэтому рамка вида не важна.
struct IslandOutline: Shape {
    var figure: IslandFigure

    typealias Edges = AnimatablePair<CGFloat, CGFloat>
    var animatableData: AnimatablePair<AnimatablePair<Edges, Edges>, AnimatablePair<Edges, Edges>> {
        get {
            AnimatablePair(AnimatablePair(Edges(figure.rest.x, figure.rest.width), Edges(figure.neck.x, figure.neck.width)),
                           AnimatablePair(Edges(figure.body.x, figure.body.width), Edges(figure.drop, figure.radius)))
        }
        set {
            figure.rest = IslandFigure.Span(x: newValue.first.first.first, width: newValue.first.first.second)
            figure.neck = IslandFigure.Span(x: newValue.first.second.first, width: newValue.first.second.second)
            figure.body = IslandFigure.Span(x: newValue.second.first.first, width: newValue.second.first.second)
            figure.drop = newValue.second.second.first
            figure.radius = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path { Path(figure.path) }
}
