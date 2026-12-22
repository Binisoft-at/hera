import SwiftUI
import HeraCore

/// Hera herself: a small glowing heart with a calm face. She breathes, blinks, thinks and smiles.
/// Only drawn shapes, so she is sharp at every size, from a 24-point badge to a full screen.
struct BuddyFace: View {
    var mood: BuddyMood = .idle
    var size: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            face(at: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func face(at time: Double) -> some View {
        let breath = sin(time * mood.breathsPerSecond * 2 * .pi)
        return ZStack {
            ForEach(0..<3, id: \.self) { ring in
                HeartShape()
                    .stroke(ringColor(ring), style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
                    .scaleEffect(0.78 + CGFloat(ring) * 0.11 + CGFloat(breath) * 0.018 * CGFloat(ring + 1))
                    .opacity(ringOpacity(ring, time))
            }
            HeartShape()
                .fill(LinearGradient(colors: [ScoreKind.sleep.gradient[0], Palette.accent, ScoreKind.strain.gradient[0]],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .scaleEffect(0.66 + CGFloat(breath) * 0.02)
                .shadow(color: Palette.accent.opacity(0.45), radius: size * 0.08)
            BuddyFeatures(mood: mood, blink: blink(time), size: size)
                .offset(y: -size * 0.04)
        }
        .rotationEffect(.degrees(mood == .concerned ? -5 : 0))
    }

    private func ringColor(_ ring: Int) -> Color {
        [ScoreKind.sleep.gradient[1], ScoreKind.recovery.gradient[1], ScoreKind.strain.gradient[1]][ring]
    }

    private func ringOpacity(_ ring: Int, _ time: Double) -> Double {
        switch mood {
        case .thinking, .speaking:
            let phase = time * (mood == .thinking ? 1.4 : 2.4) - Double(ring) * 0.33
            return 0.25 + 0.6 * (0.5 + 0.5 * sin(phase * 2 * .pi))
        case .sleeping: return 0.2
        default: return 0.55 - Double(ring) * 0.13
        }
    }

    /// 1 = eyes open, 0 = closed. A blink every few seconds.
    private func blink(_ time: Double) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let phase = time.truncatingRemainder(dividingBy: 4.7)
        return phase < 0.14 ? CGFloat(abs(phase - 0.07) / 0.07) : 1
    }
}

private struct BuddyFeatures: View {
    let mood: BuddyMood
    let blink: CGFloat
    let size: CGFloat

    var body: some View {
        VStack(spacing: size * 0.055) {
            HStack(spacing: size * 0.13) {
                eye
                eye
            }
            mouth
        }
        .foregroundStyle(Color(hex: 0x2A1420))
    }

    @ViewBuilder private var eye: some View {
        let width = size * 0.075
        switch mood {
        case .sleeping, .happy:
            // Closed eyes: a small arc, up for a smile, down for sleep.
            ArcLine(bend: mood == .happy ? -0.7 : 0.7)
                .stroke(style: StrokeStyle(lineWidth: size * 0.026, lineCap: .round))
                .frame(width: width * 1.3, height: width * 0.8)
        default:
            Capsule().frame(width: width, height: max(size * 0.012, width * 1.45 * blink))
        }
    }

    @ViewBuilder private var mouth: some View {
        let style = StrokeStyle(lineWidth: size * 0.024, lineCap: .round)
        switch mood {
        case .speaking:
            Ellipse().frame(width: size * 0.075, height: size * 0.06)
        case .concerned:
            ArcLine(bend: -0.4).stroke(style: style).frame(width: size * 0.1, height: size * 0.04)
        case .happy:
            ArcLine(bend: 1).stroke(style: style).frame(width: size * 0.15, height: size * 0.06)
        default:
            ArcLine(bend: 0.6).stroke(style: style).frame(width: size * 0.1, height: size * 0.04)
        }
    }
}

/// A line that sags (positive) or rises (negative) in the middle.
private struct ArcLine: Shape {
    var bend: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = bend > 0 ? rect.minY : rect.maxY
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: y), control: CGPoint(x: rect.midX, y: y + rect.height * 1.6 * bend))
        return path
    }
}

/// The heart from the app icon.
struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.move(to: point(0.5, 0.94))
        path.addCurve(to: point(0.03, 0.36), control1: point(0.24, 0.76), control2: point(0.03, 0.58))
        path.addCurve(to: point(0.28, 0.08), control1: point(0.03, 0.19), control2: point(0.14, 0.08))
        path.addCurve(to: point(0.5, 0.22), control1: point(0.38, 0.08), control2: point(0.46, 0.14))
        path.addCurve(to: point(0.72, 0.08), control1: point(0.54, 0.14), control2: point(0.62, 0.08))
        path.addCurve(to: point(0.97, 0.36), control1: point(0.86, 0.08), control2: point(0.97, 0.19))
        path.addCurve(to: point(0.5, 0.94), control1: point(0.97, 0.58), control2: point(0.76, 0.76))
        path.closeSubpath()
        return path
    }
}
