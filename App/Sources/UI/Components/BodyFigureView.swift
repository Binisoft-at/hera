import SwiftUI
import HeraCore

/// The body from the front and from behind, each muscle in its colour. A list with words always stands next to it, so
/// VoiceOver reads the list and skips the figure.
struct BodyFigureView: View {
    /// Muscles without a state stay grey.
    let states: [MuscleGroup: FreshnessState]
    var selected: MuscleGroup?
    var height: CGFloat = 240
    var onTap: ((MuscleGroup) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: height * 0.12) {
            ForEach(BodyFigure.Side.allCases) { side in
                VStack(spacing: Space.small) {
                    figure(BodyFigure.of(side))
                    Text(side.title).font(.caption).foregroundStyle(Palette.label)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func figure(_ figure: BodyFigure) -> some View {
        ZStack {
            BodyShape(lines: figure.outline).fill(Palette.raised)
            ForEach(figure.parts) { part in muscle(part) }
        }
        .frame(width: height * CGFloat(BodyFigure.aspect), height: height)
        .contentShape(.rect)
        .onTapGesture { place in tap(place, on: figure) }
        .allowsHitTesting(onTap != nil)
    }

    private func muscle(_ part: BodyFigure.Part) -> some View {
        let shape = BodyShape(lines: part.lines), isSelected = part.muscle == selected
        return shape
            .fill(states[part.muscle]?.fill ?? Palette.track)
            .overlay {
                if isSelected { shape.stroke(Palette.text, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round)) }
            }
            .zIndex(isSelected ? 1 : 0)
    }

    /// Half a finger beside a muscle still counts.
    private func tap(_ place: CGPoint, on figure: BodyFigure) {
        let point = SIMD2<Double>(Double(place.x / (height * CGFloat(BodyFigure.aspect))), Double(place.y / height))
        guard let muscle = figure.muscle(at: point, reach: Double(16 / height)) else { return }
        onTap?(muscle)
    }
}

private struct BodyShape: Shape {
    let lines: [BodyFigure.Line]

    func path(in rect: CGRect) -> Path {
        func point(_ place: SIMD2<Double>) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(place.x) * rect.width, y: rect.minY + CGFloat(place.y) * rect.height)
        }
        var path = Path()
        for line in lines {
            path.move(to: point(line.start))
            for curve in line.curves {
                path.addCurve(to: point(curve.end), control1: point(curve.control1), control2: point(curve.control2))
            }
            path.closeSubpath()
        }
        return path
    }
}

/// What the colours of the figure mean, in words.
struct FreshnessLegend: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.large) { items }
            VStack(alignment: .leading, spacing: Space.small) { items }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var items: some View {
        ForEach(FreshnessState.allCases, id: \.self) { state in
            HStack(spacing: Space.small) {
                Circle().fill(state.fill).frame(width: 10, height: 10).background(Palette.raised, in: .circle)
                Text(state.title).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(Palette.label)
        }
    }
}

extension FreshnessState {
    /// For bars.
    var tint: Color {
        switch self {
        case .recovered: Palette.better
        case .recovering: ScoreKind.energy.gradient[1]
        case .depleted: ScoreKind.strain.gradient[1]
        }
    }

    /// For the figure. Fresh muscles stay quiet, so the tired ones stand out by their brightness too and not only by colour.
    var fill: Color { self == .recovered ? tint.opacity(0.45) : tint }
}
