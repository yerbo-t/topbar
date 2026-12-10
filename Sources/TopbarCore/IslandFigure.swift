import CoreGraphics

/// Чёрная фигура острова от левого верхнего угла экрана: шея на высоте строки меню и тело под ней. У свёрнутого острова
/// и карточки шея и тело одной ширины, у раскрытого списка шея — сам вырез, а тело шире и срастается с ней вогнутыми уголками.
public struct IslandFigure: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public var x: CGFloat
        public var width: CGFloat
        public var maxX: CGFloat { x + width }

        public init(x: CGFloat, width: CGFloat) {
            self.x = x
            self.width = width
        }

        func mixed(with other: Span, _ share: CGFloat) -> Span {
            Span(x: x + (other.x - x) * share, width: width + (other.width - width) * share)
        }
    }

    /// Вогнутый уголок между шеей и телом и верхний угол тела.
    public static let fillet: CGFloat = 14
    public static let shoulderRadius: CGFloat = 22
    /// Пока тело ниже `straight`, остров держит ширину свёрнутого; к `spread` он раздался полностью. Любой раскрытый вид выше.
    static let straight: CGFloat = 12
    static let spread: CGFloat = 60

    /// Место свёрнутого острова: из этой ширины фигура раскрывается и в неё же возвращается.
    public var rest: Span
    public var neck: Span
    public var body: Span
    /// Нижний край выреза.
    public var shoulder: CGFloat
    /// Высота тела под вырезом.
    public var drop: CGFloat
    public var radius: CGFloat

    public init(rest: Span, neck: Span, body: Span, shoulder: CGFloat, drop: CGFloat, radius: CGFloat) {
        self.rest = rest
        self.neck = neck
        self.body = body
        self.shoulder = shoulder
        self.drop = drop
        self.radius = radius
    }

    /// Шея и тело, какими они видны при этой высоте. Ширина зависит от высоты, а не идёт с ней наравне: иначе у самого выреза
    /// тело в пару пунктов высотой торчало бы в стороны, а остров перед остановкой становился уже свёрнутого.
    public var visible: (neck: Span, body: Span) {
        let share = min(1, max(0, (drop - Self.straight) / (Self.spread - Self.straight)))
        let eased = share * share * (3 - 2 * share)
        return (rest.mixed(with: neck, eased), rest.mixed(with: body, eased))
    }

    public var path: CGPath {
        let (neck, body) = visible
        let bottom = shoulder + drop
        let path = CGMutablePath()
        path.move(to: CGPoint(x: neck.x, y: 0))
        path.addLine(to: CGPoint(x: neck.maxX, y: 0))
        let right = side(overhang: body.maxX - neck.maxX)
        let left = side(overhang: neck.x - body.x)
        if right.top > 0 {
            path.addArc(tangent1End: CGPoint(x: neck.maxX, y: shoulder), tangent2End: CGPoint(x: body.maxX, y: shoulder), radius: right.fillet)
            path.addArc(tangent1End: CGPoint(x: body.maxX, y: shoulder), tangent2End: CGPoint(x: body.maxX, y: bottom), radius: right.top)
        }
        path.addArc(tangent1End: CGPoint(x: body.maxX, y: bottom), tangent2End: CGPoint(x: body.x, y: bottom), radius: right.bottom)
        path.addArc(tangent1End: CGPoint(x: body.x, y: bottom), tangent2End: CGPoint(x: body.x, y: 0), radius: left.bottom)
        if left.top > 0 {
            path.addArc(tangent1End: CGPoint(x: body.x, y: shoulder), tangent2End: CGPoint(x: neck.x, y: shoulder), radius: left.top)
            path.addArc(tangent1End: CGPoint(x: neck.x, y: shoulder), tangent2End: CGPoint(x: neck.x, y: 0), radius: left.fillet)
        }
        path.closeSubpath()
        return path
    }

    /// Радиусы одной стороны: пока тело выступает за шею ненамного, вогнутый и верхний углы делят выступ между собой.
    private func side(overhang: CGFloat) -> (fillet: CGFloat, top: CGFloat, bottom: CGFloat) {
        guard overhang > 0.01 else { return (0, 0, min(radius, (shoulder + drop) / 2)) }
        let top = min(Self.shoulderRadius, overhang * 0.6, drop / 2)
        return (min(Self.fillet, overhang - top, shoulder), top, min(radius, drop - top))
    }
}
