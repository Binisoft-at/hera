import SwiftUI
import HeraCore

extension ProgramItem {
    /// The colours of a session: the ones of the score it helps most.
    var sessionScore: ScoreKind {
        switch activity {
        case .activity?: .strain
        case .breathing?, .meditation?: .stress
        case .audio?, .reading?: .sleep
        case .sauna?, .cold?: .recovery
        case .measurement?: .energy
        case .routine?, nil: isMindful ? .stress : .recovery
        }
    }

    /// A pause inside a workout looks different from the work.
    func score(of step: RunStep?) -> ScoreKind { isWorkout && step?.step.kind == .rest ? .recovery : sessionScore }
}

/// A soft light behind the page, so a session feels like a place of its own. No stronger than this: the small words on it have to stay
/// readable in light and dark.
struct SessionBackdrop: View {
    let score: ScoreKind

    var body: some View {
        ZStack {
            Palette.background
            RadialGradient(colors: [score.gradient[0].opacity(0.16), score.gradient[1].opacity(0.06), .clear], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 10, endRadius: 420)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A page of the player that scrolls, with the soft light behind it.
struct SessionPage<Content: View>: View {
    let score: ScoreKind
    var spacing: CGFloat = Space.large
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, Space.page)
                .padding(.bottom, Space.section)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
        .background { SessionBackdrop(score: score) }
    }
}

/// How far the session is: one little bar per step, or per few steps when there are many.
struct SessionBars: View {
    let model: SessionModel

    var body: some View {
        let shares = SessionDisplay.bars(model.run, at: model.now)
        HStack(spacing: 4) {
            ForEach(shares.indices, id: \.self) { index in bar(shares[index]) }
        }
        .frame(height: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Progress", "Fortschritt"))
        .accessibilityValue(tr("Step \(model.run.index + 1) of \(model.run.steps.count)", "Schritt \(model.run.index + 1) von \(model.run.steps.count)"))
    }

    private func bar(_ share: Double) -> some View {
        let tint = model.item.sessionScore
        return GeometryReader { proxy in
            Capsule().fill(Palette.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint.barGradient).frame(width: proxy.size.width * share).animation(.linear(duration: 0.15), value: share)
                }
        }
    }
}

/// A round button of glass, big enough for tired hands.
struct SessionRoundButton: View {
    let title: String
    let symbol: String
    var size: CGFloat = 24
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.86, weight: .semibold))
                .frame(width: size + 12, height: size + 12)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityLabel(title)
        .help(title)
    }
}
