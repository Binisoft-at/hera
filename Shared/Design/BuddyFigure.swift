import SwiftUI
import HeraCore

/// Hera herself: a soft coral heart with a calm face, a warm band and a small glowing heart. All pictures come from one 3D model
/// (design/buddy), so she looks the same in every pose and at every size.
///
/// She stands still. When her pose changes, she fades over and nods once; with Reduce Motion she only changes. With "Quiet" in the buddy
/// settings she isn't there at all, and the text next to her takes the room. VoiceOver doesn't mention her, because the text says the same.
struct BuddyFigure: View {
    enum Style {
        /// Body and face only. For everything up to 64 points.
        case avatar
        /// From head to toe, with hands and feet.
        case figure
    }

    var mood: BuddyMood = .idle
    /// Her height.
    var size: CGFloat = 48
    /// nil: whatever fits the size.
    var style: Style?

    @Environment(\.buddyPresence) private var presence
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What she shows right now. A celebration ends by itself.
    @State private var shown: BuddyMood?
    @State private var nods = 0

    var body: some View {
        if presence.showsFigure {
            picture
                .frame(width: size * proportion, height: size)
                .animation(reduceMotion ? nil : .easeInOut(duration: Motion.standard), value: pose)
                .task(id: mood) { await change() }
                .accessibilityHidden(true)
        }
    }

    private var pose: BuddyMood { shown ?? mood }

    #if os(watchOS)
    // The watch only has the small pictures.
    private var kind: Style { .avatar }
    #else
    private var kind: Style { style ?? (size > 64 ? .figure : .avatar) }
    #endif

    /// Width to height of the pictures.
    private var proportion: CGFloat { kind == .avatar ? 1 : 1.2 }

    private var picture: some View {
        ZStack(alignment: .bottom) {
            if kind == .figure {
                Ellipse()
                    .fill(.black.opacity(0.16))
                    .frame(width: size * 0.62, height: size * 0.055)
                    .blur(radius: size * 0.025)
                    .offset(y: size * 0.012)
            }
            Image(kind == .avatar ? "hera_avatar_\(pose.rawValue)" : "hera_figure_\(pose.rawValue)")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .id(pose)
                .transition(.opacity)
                .keyframeAnimator(initialValue: 0.0, trigger: nods) { figure, angle in
                    figure.rotationEffect(.degrees(angle), anchor: .bottom)
                } keyframes: { _ in
                    CubicKeyframe(2.4, duration: Motion.gesture * 0.4)
                    CubicKeyframe(0, duration: Motion.gesture * 0.6)
                }
        }
    }

    private func change() async {
        let isFirst = shown == nil
        shown = mood
        guard !reduceMotion else { return }
        if kind == .figure, !isFirst || mood == .celebrating { nods += 1 }
        guard mood.afterwards != mood else { return }
        try? await Task.sleep(for: .seconds(Motion.celebration))
        guard !Task.isCancelled else { return }
        shown = mood.afterwards
    }
}

extension EnvironmentValues {
    /// How much of Hera the person wants to see. Set once at the root of every window.
    @Entry var buddyPresence: BuddyPresence = .compact
}

/// A plain heart, for marks and for the breathing exercise. It is not Hera: she only exists as the pictures of her.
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
