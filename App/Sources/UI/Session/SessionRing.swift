import SwiftUI
import HeraCore

/// The clock of a step: how much is done as a ring, how much is left as a number.
struct SessionRing: View {
    let model: SessionModel
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var line: CGFloat { max(10, size * 0.05) }
    private var share: Double { model.run.stepProgress(model.now) ?? 0 }
    private var score: ScoreKind { model.item.score(of: model.step) }

    var body: some View {
        ZStack {
            Circle().inset(by: line / 2).stroke(Palette.track, lineWidth: line)
            Circle()
                .inset(by: line / 2)
                .trim(from: 0, to: max(0.002, share))
                .stroke(score.ringGradient(filled: share), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: score.gradient[1].opacity(0.3), radius: line * 0.6)
                .animation(.linear(duration: 0.12), value: share)
            VStack(spacing: Space.small) {
                if model.step?.step.kind == .audio {
                    Image(systemName: "waveform")
                        .font(.system(size: size * 0.16, weight: .light))
                        .foregroundStyle(score.ink)
                }
                Text(left)
                    .font(.system(size: size * (model.step?.step.kind == .audio ? 0.15 : 0.25), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .snappy, value: left)
                note
            }
            .padding(line * 2.2)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Time left in this step", "Restzeit in diesem Schritt"))
        .accessibilityValue([model.remaining.map { PlanDuration.text($0.rounded(.up)) }, model.step?.step.intensity?.title].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var left: String { PlanDuration.clock((model.remaining ?? 0).rounded(.up)) }

    @ViewBuilder private var note: some View {
        if model.isPaused {
            Pill(text: tr("Paused", "Pausiert"), symbol: "pause.fill", tint: Palette.body)
        } else if let intensity = model.step?.step.intensity {
            Pill(text: intensity.title, symbol: intensity.isHard ? "flame.fill" : "heart.fill", tint: Palette.body)
        }
    }
}

/// Grows while breathing in and shrinks while breathing out, exactly as long as the pattern says.
struct SessionBreath: View {
    let model: SessionModel
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var score: ScoreKind { model.item.score(of: model.step) }

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.2 : 1.0 / 60, paused: model.isPaused)) { timeline in
            let moment = model.breath(at: model.isPaused ? model.now : timeline.date)
            ZStack {
                shape(moment)
                words(moment)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Breathing", "Atmung"))
        .accessibilityValue(model.step?.step.breath?.title ?? "")
    }

    @ViewBuilder private func shape(_ moment: BreathPattern.Moment?) -> some View {
        // Without motion the circle stays, and only the ring around it shows the time.
        let fullness = reduceMotion ? 0.6 : moment?.fullness ?? 0
        ZStack {
            petal(0.50 + 0.50 * fullness, opacity: 0.14)
            petal(0.44 + 0.40 * fullness, opacity: 0.22)
            petal(0.38 + 0.30 * fullness, opacity: 0.34)
            Circle().inset(by: 1.5).stroke(score.gradient[1].opacity(0.22), lineWidth: 1.5)
            if let moment {
                Circle()
                    .inset(by: 1.5)
                    .trim(from: 0, to: max(0.002, moment.progress))
                    .stroke(score.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }

    private func petal(_ scale: Double, opacity: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [score.gradient[0], score.gradient[1]], center: .center, startRadius: 0, endRadius: size / 2))
            // The colours are bright in the dark, and the words in the middle have to stay readable.
            .opacity(scheme == .dark ? opacity * 0.5 : opacity)
            .scaleEffect(scale)
    }

    @ViewBuilder private func words(_ moment: BreathPattern.Moment?) -> some View {
        VStack(spacing: 2) {
            if model.isPaused {
                Text(tr("Paused", "Pausiert")).font(.title2.weight(.semibold))
            } else if let moment {
                Text(moment.phase.title).font(.title2.weight(.semibold)).id(moment.phase)
                Text(verbatim: "\(Int(moment.secondsLeft.rounded(.up)))")
                    .font(.system(size: size * 0.15, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            } else {
                Text(tr("Get ready", "Mach dich bereit")).font(.title3.weight(.medium))
            }
        }
        .foregroundStyle(Palette.text)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
        .padding(size * 0.2)
    }
}
