import Foundation
import HeraBase

/// A calm drawing of a body, from the front or from behind, with one part for each muscle group that shows on that side.
/// Every point lies in a box of 0…1 in both directions, and the box is `aspect` times as wide as it is high.
public struct BodyFigure: Equatable, Sendable {
    public enum Side: String, CaseIterable, Identifiable, Sendable {
        case front, back

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .front: tr("Front", "Vorne")
            case .back: tr("Back", "Hinten")
            }
        }
    }

    /// A closed, smooth line.
    public struct Line: Equatable, Sendable {
        public struct Curve: Equatable, Sendable {
            public let control1: SIMD2<Double>
            public let control2: SIMD2<Double>
            public let end: SIMD2<Double>
        }

        public let start: SIMD2<Double>
        public let curves: [Curve]
    }

    /// One muscle group with all its pieces, left and right.
    public struct Part: Equatable, Identifiable, Sendable {
        public let muscle: MuscleGroup
        public let lines: [Line]
        public var id: MuscleGroup { muscle }
    }

    public static let aspect = 0.5
    public static let front = BodyFigure(.front, muscles: BodyFigureData.front)
    public static let back = BodyFigure(.back, muscles: BodyFigureData.back)

    public static func of(_ side: Side) -> BodyFigure { side == .front ? front : back }

    public let side: Side
    /// Head, body with legs, and arms. They overlap, so fill them together.
    public let outline: [Line]
    public let parts: [Part]

    private init(_ side: Side, muscles: [(MuscleGroup, [Double])]) {
        self.side = side
        let arm = Self.points(BodyFigureData.arm)
        outline = [Self.closed(BodyFigureData.trunk), arm, Self.mirrored(arm), Self.closed(BodyFigureData.head)].map { Line(through: $0) }
        var order: [MuscleGroup] = [], lines: [MuscleGroup: [Line]] = [:]
        for (muscle, numbers) in muscles {
            if lines[muscle] == nil { order.append(muscle) }
            let half = Self.points(numbers)
            lines[muscle, default: []] += [half, Self.mirrored(half)].map { Line(through: $0, middleGap: Self.middleGap) }
        }
        parts = order.map { Part(muscle: $0, lines: lines[$0] ?? []) }
    }

    // MARK: Touch

    /// The muscle at a point of the box. Many muscles are smaller than a finger, so the nearest one within `reach`, a share
    /// of the height, counts too.
    public func muscle(at point: SIMD2<Double>, reach: Double = 0) -> MuscleGroup? {
        var nearest: MuscleGroup?, shortest = Double.infinity
        for part in parts {
            for line in part.lines {
                if line.contains(point) { return part.muscle }
                let distance = line.distance(to: point)
                if distance <= reach, distance < shortest { (nearest, shortest) = (part.muscle, distance) }
            }
        }
        return nearest
    }

    // MARK: From the numbers to points

    /// Keeps the two halves of a muscle apart on the middle line.
    private static let middleGap = 0.008

    private static func points(_ numbers: [Double]) -> [SIMD2<Double>] {
        (0..<numbers.count / 2).map { index in
            let x: Double = 0.5 + numbers[2 * index] / 100, y: Double = numbers[2 * index + 1] / 200
            return SIMD2(x, y)
        }
    }

    /// The other half. Turned round as well, so that every line runs the same way and overlapping parts leave no holes.
    private static func mirrored(_ points: [SIMD2<Double>]) -> [SIMD2<Double>] { points.reversed().map { SIMD2(1 - $0.x, $0.y) } }

    /// A line from the middle down one side, and back up the other one.
    private static func closed(_ half: [Double]) -> [SIMD2<Double>] {
        let side = points(half)
        return side + mirrored(side).filter { $0.x < 0.5 }
    }
}

extension BodyFigure.Line {
    /// Runs smoothly through all points. Where the line turns sharply the bends get short, so that tips stay slim.
    init(through points: [SIMD2<Double>], middleGap: Double? = nil) {
        let count = points.count
        let isRight = points.reduce(0) { $0 + $1.x } >= 0.5 * Double(count)
        func direction(_ way: SIMD2<Double>) -> SIMD2<Double> { way / max(Self.length(way), 1e-9) }
        func tangent(_ index: Int) -> SIMD2<Double> {
            direction(Self.upright(points[(index + 1) % count]) - Self.upright(points[(index + count - 1) % count]))
        }
        func clear(_ point: SIMD2<Double>) -> SIMD2<Double> {
            guard let middleGap else { return point }
            return SIMD2(isRight ? max(point.x, 0.5 + middleGap) : min(point.x, 0.5 - middleGap), point.y)
        }
        start = points[0]
        curves = points.indices.map { index in
            let next = (index + 1) % count
            let from = Self.upright(points[index]), to = Self.upright(points[next]), way = to - from
            func bend(_ tangent: SIMD2<Double>) -> SIMD2<Double> {
                let agreement = max(0, Self.dot(tangent, direction(way)))
                let reach: Double = 0.36 * Self.length(way) * (0.3 + 0.7 * agreement)
                return tangent * reach
            }
            return Curve(control1: clear(Self.boxed(from + bend(tangent(index)))), control2: clear(Self.boxed(to - bend(tangent(next)))), end: points[next])
        }
    }

    /// The line as a polygon.
    func corners(steps: Int = 6) -> [SIMD2<Double>] {
        var from = start, corners: [SIMD2<Double>] = []
        for curve in curves {
            for step in 0..<steps {
                let t = Double(step) / Double(steps), rest = 1 - t
                let first: Double = rest * rest * rest, second: Double = 3 * rest * rest * t
                let third: Double = 3 * rest * t * t, fourth: Double = t * t * t
                var corner = from * first
                corner += curve.control1 * second
                corner += curve.control2 * third
                corner += curve.end * fourth
                corners.append(corner)
            }
            from = curve.end
        }
        return corners
    }

    private var edges: [(from: SIMD2<Double>, to: SIMD2<Double>)] {
        let corners = corners()
        return corners.indices.map { (corners[$0], corners[($0 + 1) % corners.count]) }
    }

    func contains(_ point: SIMD2<Double>) -> Bool {
        var isInside = false
        for edge in edges where (edge.from.y > point.y) != (edge.to.y > point.y) {
            let share: Double = (point.y - edge.from.y) / (edge.to.y - edge.from.y)
            let crossing: Double = edge.from.x + share * (edge.to.x - edge.from.x)
            if point.x < crossing { isInside.toggle() }
        }
        return isInside
    }

    /// As a share of the figure's height.
    func distance(to point: SIMD2<Double>) -> Double {
        let place = Self.upright(point)
        var shortest = Double.infinity
        for edge in edges {
            let from = Self.upright(edge.from), way = Self.upright(edge.to) - from
            let length = Self.length(way), along = Self.dot(place - from, way)
            let share = length > 0 ? Stats.clamp(along / (length * length), 0, 1) : 0
            shortest = min(shortest, Self.length(place - from - way * share))
        }
        return shortest
    }

    private static func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.x + a.y * b.y }
    private static func length(_ way: SIMD2<Double>) -> Double { dot(way, way).squareRoot() }
    /// Lengths and angles need the same scale in both directions.
    private static func upright(_ point: SIMD2<Double>) -> SIMD2<Double> { SIMD2(point.x * BodyFigure.aspect, point.y) }
    private static func boxed(_ point: SIMD2<Double>) -> SIMD2<Double> { SIMD2(point.x / BodyFigure.aspect, point.y) }
}
