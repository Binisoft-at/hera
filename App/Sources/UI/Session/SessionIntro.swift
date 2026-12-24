import SwiftUI
import HeraCore

/// Before it starts: what the session is, how it sounds, and one button.
struct SessionIntro: View {
    let model: SessionModel
    @State private var showsAll = false

    private var item: ProgramItem { model.item }
    /// The app this session was made for, only if the person has it.
    private var partner: PartnerApp? { item.partner.flatMap { app in SiblingApp(rawValue: app.rawValue).map(SiblingApps.knows) == true ? app : nil } }
    /// Every step once; rounds are written behind it.
    private var steps: [RunStep] { model.run.steps.filter { ($0.round ?? 1) == 1 } }

    var body: some View {
        SessionPage(score: item.sessionScore, spacing: Space.section) {
            header
            if let open = model.open { openCard(open) }
            SessionVoiceCard(model: model)
            if !steps.isEmpty, item.steps.count > 1 { stepsCard }
            if !item.note.isEmpty || page != nil || partner != nil { noteCard }
            if !model.earlier.isEmpty { earlierCard }
        }
        // A bar, not an inset: the list fades out behind it instead of running through the button.
        .safeAreaBar(edge: .bottom, spacing: 0) { startButtons }
        .task { await model.prepareVoice() }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: Space.medium) {
            Image(systemName: item.symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(item.sessionScore.ink)
                .frame(width: 104, height: 104)
                .background(item.sessionScore.gradient[0].opacity(0.22), in: .circle)
                .accessibilityHidden(true)
            Text(item.title).font(.title.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            facts
            if !item.text.isEmpty { Text(item.text).font(.body).foregroundStyle(Palette.body) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, Space.medium)
    }

    private var facts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.small) { pills }
            VStack(spacing: Space.small) { pills }
        }
    }

    /// In the colour of the text: the paler grey and the colour of the score get lost on the light behind the page.
    @ViewBuilder private var pills: some View {
        if let seconds = item.plannedSeconds { Pill(text: PlanDuration.about(seconds), symbol: "clock", tint: Palette.body) }
        if let intensity = item.intensity { Pill(text: intensity.title, symbol: intensity.isHard ? "flame.fill" : "heart.fill", tint: Palette.body) }
        if let program = model.program { Pill(text: program.title, symbol: "list.bullet.clipboard", tint: Palette.body) }
    }

    private func openCard(_ run: SessionRun) -> some View {
        HeraCard {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "pause.fill", tint: item.sessionScore.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("You paused here", "Hier hast du pausiert")).font(.headline).foregroundStyle(Palette.text)
                    ShortText(tr("Step \(run.index + 1)/\(run.steps.count): \(run.current?.headline ?? "")", "Schritt \(run.index + 1)/\(run.steps.count): \(run.current?.headline ?? "")"))
                        .font(.subheadline).foregroundStyle(Palette.label)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Steps

    private var stepsCard: some View {
        let shown = showsAll ? steps : Array(steps.prefix(6))
        return VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("What you'll do", "Das machst du"))
            HeraCard {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { step in
                        stepRow(step)
                        if step.index != shown.last?.index { Hairline() }
                    }
                    if steps.count > shown.count {
                        Hairline()
                        Button(tr("Show all \(steps.count) steps", "Alle \(steps.count) Schritte zeigen")) { withAnimation(.snappy) { showsAll = true } }
                            .buttonStyle(.plain)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func stepRow(_ step: RunStep) -> some View {
        HStack(spacing: Space.medium) {
            Image(systemName: step.symbol).foregroundStyle(item.score(of: step).ink).frame(width: 26).accessibilityHidden(true)
            SessionStepLine(item: item, step: step, showsRound: false)
            if let rounds = step.rounds, rounds > 1 { Pill(text: "\(rounds) ×").accessibilityLabel(tr("\(rounds) rounds", "\(rounds) Runden")) }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var noteCard: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.small) {
                if !item.note.isEmpty { note(item.note, symbol: "note.text") }
                if let partner {
                    note(tr("\(partner.title) is made for this session. You can do it here too.", "\(partner.title) ist für diese Einheit gemacht. Du kannst sie auch hier machen."), symbol: "app.connected.to.app.below.fill")
                }
                if let page {
                    Link(destination: page) { Label(tr("Open the page about it", "Seite dazu öffnen"), systemImage: "arrow.up.right.square") }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label { Text(text).font(.subheadline).foregroundStyle(Palette.body) } icon: { Image(systemName: symbol).foregroundStyle(Palette.label) }
    }

    /// The web page the author added.
    private var page: URL? {
        guard let url = URL(string: item.link), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    private var earlierCard: some View {
        let marks = Array(model.earlier.prefix(3)), today = DayKey(Date())
        return VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Last times", "Zuletzt gemacht"), detail: count)
            HeraCard {
                VStack(spacing: Space.small) {
                    ForEach(marks, id: \.self) { mark in
                        ValueRow(title: HeraFormat.relativeDay(mark.day, today: today), value: mark.seconds.map { PlanDuration.about($0) } ?? "",
                                 symbol: mark.state == .done ? "checkmark" : "circle.lefthalf.filled", tint: mark.state == .done ? Palette.better : Palette.label,
                                 note: mark.state == .done ? nil : tr("Partly", "Teilweise"))
                    }
                }
            }
        }
    }

    private var count: String { model.earlier.count == 1 ? tr("Once so far", "Bisher einmal") : tr("\(model.earlier.count) times so far", "Bisher \(model.earlier.count) Mal") }

    // MARK: Start

    private var startButtons: some View {
        VStack(spacing: Space.small) {
            Button { model.start(goesOn: model.open != nil) } label: {
                HStack(spacing: Space.small) {
                    if model.isStarting { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill") }
                    Text(startTitle)
                }
                .font(.headline)
                .frame(maxWidth: 420, minHeight: 36)
            }
            // Solid: glass over a list of steps lets their words through.
            .buttonStyle(.heraMain)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            if model.open != nil {
                Button(tr("Start from the beginning", "Von vorne beginnen")) { model.start() }.buttonStyle(.glass).controlSize(.large)
            }
        }
        .disabled(model.isStarting)
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.medium)
        .frame(maxWidth: .infinity)
    }

    private var startTitle: String {
        if model.open != nil { return tr("Go on", "Weitermachen") }
        switch model.voiceState {
        case .asks, .loading, .failed: return tr("Start with the device voice", "Mit Gerätestimme starten")
        case .silent, .device, .ready: return tr("Start", "Starten")
        }
    }
}
