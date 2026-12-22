import Foundation
import Testing
@testable import HeraCore
import HeraBase

@Suite("The drawing of the body")
struct BodyFigureTests {
    private let figures = BodyFigure.Side.allCases.map(BodyFigure.of)

    @Test("Every muscle group is on the figure, and none twice on one side")
    func complete() {
        #expect(Set(figures.flatMap(\.parts).map(\.muscle)) == Set(MuscleGroup.allCases))
        for figure in figures {
            #expect(Set(figure.parts.map(\.muscle)).count == figure.parts.count)
            #expect(figure.parts.allSatisfy { !$0.lines.isEmpty && $0.lines.count.isMultiple(of: 2) })
        }
    }

    @Test("Everything stays inside the box, and both halves mirror each other")
    func symmetric() {
        for figure in figures {
            for part in figure.parts {
                let corners = part.lines.map { $0.corners() }
                for corner in corners.joined() { #expect((0...1).contains(corner.x) && (0...1).contains(corner.y)) }
                for pair in stride(from: 0, to: corners.count, by: 2) {
                    let left = corners[pair + 1].map(\.x).min() ?? 0, right = corners[pair].map(\.x).max() ?? 0
                    #expect(abs(left + right - 1) < 0.001)
                    #expect(corners[pair].allSatisfy { $0.x > 0.5 } && corners[pair + 1].allSatisfy { $0.x < 0.5 })
                }
            }
            for corner in figure.outline.flatMap({ $0.corners() }) { #expect((0...1).contains(corner.x) && (0...1).contains(corner.y)) }
        }
    }

    @Test("Overlapping parts of the outline run the same way round, so filling them leaves no holes")
    func direction() {
        func area(_ corners: [SIMD2<Double>]) -> Double {
            var sum = 0.0
            for index in corners.indices {
                let a = corners[index], b = corners[(index + 1) % corners.count]
                sum += a.x * b.y - b.x * a.y
            }
            return sum
        }
        for figure in figures { #expect(figure.outline.allSatisfy { area($0.corners()) > 0 }) }
    }

    @Test("A muscle keeps clear of its neighbours")
    func apart() {
        for figure in figures {
            for part in figure.parts {
                let others = figure.parts.filter { $0.muscle != part.muscle }.flatMap(\.lines)
                let corners = part.lines.flatMap { $0.corners() }
                #expect(!corners.contains { corner in others.contains { $0.contains(corner) } }, "\(figure.side) \(part.muscle)")
            }
        }
    }

    @Test("A tap finds the muscle under the finger, or the nearest one")
    func touch() {
        #expect(BodyFigure.front.muscle(at: [0.6, 0.25]) == .chest && BodyFigure.front.muscle(at: [0.4, 0.25]) == .chest)
        #expect(BodyFigure.front.muscle(at: [0.62, 0.64]) == .quads && BodyFigure.back.muscle(at: [0.6, 0.54]) == .glutes)
        #expect(BodyFigure.back.muscle(at: [0.6, 0.35]) == .lats)
        // Beside the arm: only with some reach.
        #expect(BodyFigure.front.muscle(at: [0.84, 0.33]) == nil && BodyFigure.front.muscle(at: [0.84, 0.33], reach: 0.05) == .biceps)
        // The head and the corners belong to nobody.
        for figure in figures {
            #expect(figure.muscle(at: [0.5, 0.04], reach: 0.05) == nil && figure.muscle(at: [0, 1], reach: 0.05) == nil)
        }
        #expect(BodyFigure.front.muscle(at: [.nan, .nan], reach: 0.05) == nil)
    }
}
