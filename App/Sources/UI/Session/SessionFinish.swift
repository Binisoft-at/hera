import SwiftUI
import HeraCore

/// The end: what was done, and that it is saved.
struct SessionFinish: View {
    let model: SessionModel
    @Environment(\.dismiss) private var dismiss

    private var summary: SessionSummary { SessionSummary(model.run) }

    var body: some View {
        SessionPage(score: model.outcome == .tooLittle ? model.item.sessionScore : .recovery) {
            VStack(spacing: Space.large) {
                SessionRingOfEnd(model: model)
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
    }

    private var title: String {
        switch model.outcome {
        case .done: tr("Finished", "Geschafft")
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
                        ShortText(fact.value).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text).minimumScaleFactor(0.7)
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
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label { Text(text).foregroundStyle(Palette.label) } icon: { Image(systemName: symbol).foregroundStyle(Palette.better) }.font(.footnote)
    }

    private var buttons: some View {
        VStack(spacing: Space.small) {
            Button { dismiss() } label: { Text(tr("Done", "Fertig")).font(.headline).frame(maxWidth: 420, minHeight: 36) }
                .buttonStyle(.heraMain)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            if model.outcome != .done, !model.wasDone {
                Button(tr("Count as done anyway", "Trotzdem als erledigt zählen")) { withAnimation(.snappy) { model.countAsDone() } }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.medium)
        .frame(maxWidth: .infinity)
    }
}

/// A ring closes once around Hera. She only celebrates when the session was finished; after a quiet one she rests. Without her the symbol of
/// what was done stands in the ring.
private struct SessionRingOfEnd: View {
    let model: SessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.buddyPresence) private var presence
    @State private var share = 0.0

    private static let width: CGFloat = 172, line: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().inset(by: Self.line / 2).stroke(Palette.track, lineWidth: Self.line)
            Circle()
                .inset(by: Self.line / 2)
                .trim(from: 0, to: share)
                .stroke(ScoreKind.recovery.ringGradient(filled: share), style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if presence.showsFigure {
                BuddyFigure(mood: mood, size: 96)
            } else {
                Image(systemName: model.outcome == .done ? "checkmark" : model.item.symbol)
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(model.outcome == .done ? Palette.better : Palette.body)
            }
        }
        .frame(width: Self.width, height: Self.width)
        .onAppear { close() }
        .onChange(of: model.outcome) { _, _ in close() }
        .accessibilityHidden(true)
    }

    private var mood: BuddyMood {
        switch model.outcome {
        case .done: isQuiet ? .resting : .celebrating
        case .partly: .idle
        case .tooLittle: .resting
        }
    }

    /// Nobody wants to be cheered at right after a meditation or before falling asleep.
    private var isQuiet: Bool { model.item.isMindful || [.stress, .sleep].contains(model.item.sessionScore) }

    /// Whole when it counts as done, otherwise the part of the steps that was done.
    private func close() {
        let run = model.run
        let end = model.outcome == .done ? 1 : Double(run.completed.count) / Double(max(1, run.steps.count))
        withAnimation(reduceMotion ? nil : .smooth(duration: Motion.celebration)) { share = end }
    }
}
