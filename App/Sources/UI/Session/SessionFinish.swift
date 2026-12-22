import SwiftUI
import HeraCore

/// The end: a small celebration, what was done, and that it is saved.
struct SessionFinish: View {
    let model: SessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var isShown = false

    private var summary: SessionSummary { SessionSummary(model.run) }

    var body: some View {
        SessionPage(score: model.outcome == .tooLittle ? model.item.sessionScore : .recovery) {
            VStack(spacing: Space.large) {
                SessionCelebration(isFull: model.outcome == .done, isQuiet: model.outcome == .tooLittle)
                VStack(spacing: Space.small) {
                    Text(title).font(.largeTitle.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    Text(message).font(.body).foregroundStyle(Palette.body)
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.section)
            facts
            if !summary.answers.isEmpty { answers }
            saved
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { buttons }
        .opacity(isShown ? 1 : 0)
        .onAppear { withAnimation(.smooth(duration: 0.6)) { isShown = true } }
    }

    private var title: String {
        switch model.outcome {
        case .done: tr("Well done", "Geschafft")
        case .partly: tr("A good part", "Ein guter Teil")
        case .tooLittle: tr("Maybe later", "Vielleicht später")
        }
    }

    private var message: String {
        switch model.outcome {
        case .done:
            let times = model.earlier.filter { $0.state == .done }.count + 1
            return times > 1 ? tr("“\(model.item.title)” for the \(ordinal(times)) time.", "„\(model.item.title)“ zum \(times). Mal.") : tr("“\(model.item.title)” is done.", "„\(model.item.title)“ ist erledigt.")
        case .partly: return tr("You did part of it. That counts too.", "Einen Teil hast du gemacht. Auch das zählt.")
        case .tooLittle where model.wasDone: return tr("That was only the beginning. What you did before still counts.", "Das war erst der Anfang. Was du davor gemacht hast, zählt weiter.")
        case .tooLittle: return tr("That was only the beginning, so it isn't ticked off yet.", "Das war erst der Anfang, darum ist die Einheit noch nicht abgehakt.")
        }
    }

    private func ordinal(_ number: Int) -> String {
        let ending = (11...13).contains(number % 100) ? "th" : number % 10 == 1 ? "st" : number % 10 == 2 ? "nd" : number % 10 == 3 ? "rd" : "th"
        return "\(number)\(ending)"
    }

    private var facts: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.medium)], spacing: Space.medium) {
            ForEach(summary.facts) { fact in
                HeraCard {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(fact.title, systemImage: fact.symbol).font(.footnote).foregroundStyle(Palette.label)
                        Text(fact.value).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text).minimumScaleFactor(0.7)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var answers: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("What you noted", "Was du notiert hast"))
            HeraCard {
                VStack(spacing: Space.small) {
                    ForEach(summary.answers) { row in
                        ValueRow(title: row.title, value: row.value, symbol: row.symbol, tint: model.item.sessionScore.ink)
                        if row.id != summary.answers.last?.id { Hairline() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var saved: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            if model.outcome != .tooLittle {
                note(model.planned == nil ? tr("Saved with your sessions", "Bei deinen Einheiten gesichert") : tr("Ticked off in your plan", "In deinem Plan abgehakt"), symbol: "checkmark.circle.fill")
            }
            if model.savedMindful { note(tr("Goes to Apple Health as mindful minutes", "Geht als Achtsamkeitsminuten an Apple Health"), symbol: "heart.fill") }
        }
        .padding(.horizontal, 4)
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label { Text(text).foregroundStyle(Palette.label) } icon: { Image(systemName: symbol).foregroundStyle(Palette.better) }.font(.footnote)
    }

    private var buttons: some View {
        VStack(spacing: Space.small) {
            Button { dismiss() } label: { Text(tr("Done", "Fertig")).font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: 420, minHeight: 36) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            if model.outcome != .done, !model.wasDone {
                Button(tr("Count as done anyway", "Trotzdem als erledigt zählen")) { withAnimation(.snappy) { model.countAsDone() } }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.medium)
        .frame(maxWidth: .infinity)
    }
}

/// Hera is happy, a ring closes around her, and a few sparks rise once. Nothing moves with Reduce Motion.
private struct SessionCelebration: View {
    let isFull: Bool
    let isQuiet: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var share = 0.0
    @State private var began = Date()

    private static let length = 2.6
    private static let kinds: [ScoreKind] = [.recovery, .energy, .strain]

    var body: some View {
        ZStack {
            if !isQuiet, !reduceMotion { sparks }
            Circle().stroke(Palette.track, lineWidth: 8).frame(width: 148, height: 148)
            Circle()
                .trim(from: 0, to: share)
                .stroke(ScoreKind.recovery.ringGradient(filled: share), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 148, height: 148)
            BuddyFigure(mood: isQuiet ? .resting : .celebrating, size: 96)
        }
        .frame(width: 230, height: 200)
        .onAppear { close() }
        .onChange(of: isFull) { _, _ in close() }
        .accessibilityHidden(true)
    }

    private func close() {
        let end: Double = isFull ? 1 : isQuiet ? 0.1 : 0.6
        guard !reduceMotion else { share = end; return }
        began = Date()
        withAnimation(.spring(response: 1.1, dampingFraction: 0.85).delay(0.15)) { share = end }
    }

    private var sparks: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
            let time = timeline.date.timeIntervalSince(began)
            Canvas { context, size in
                guard time < Self.length else { return }
                for index in 0..<18 { draw(index, time: time, in: &context, size: size) }
            }
        }
    }

    /// Each spark flies outwards, slows down and fades.
    private func draw(_ index: Int, time: Double, in context: inout GraphicsContext, size: CGSize) {
        let delay = Double(index % 5) * 0.08
        let progress = min(1, max(0, (time - delay) / (Self.length - 0.5)))
        guard progress > 0, progress < 1 else { return }
        let angle = Double(index) / 18 * 2 * .pi + Double(index % 3) * 0.2
        let eased = 1 - pow(1 - progress, 3)
        let distance = 70 + (34 + Double(index % 4) * 9) * eased
        let x = size.width / 2 + CGFloat(cos(angle) * distance), y = size.height / 2 + CGFloat(sin(angle) * distance)
        let radius = CGFloat(2.2 + Double(index % 3)) * CGFloat(1 - progress * 0.5)
        let kind = Self.kinds[index % 3]
        let dot = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        context.fill(dot, with: .color(kind.gradient[1].opacity(1 - progress)))
    }
}
