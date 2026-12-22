import SwiftUI
import HeraCore

extension PlanDuration {
    /// "5 min" instead of "5 min 21 s": from two minutes on nobody plans with seconds, and the parts of a guide never add up evenly.
    static func about(_ seconds: Double) -> String { text(seconds >= 120 ? (seconds / 60).rounded() * 60 : seconds) }
}

/// Tests of the program with their day and, if there is one, the value.
struct ProgramMilestonesSection: View {
    let program: Program
    let milestones: [MilestoneProgress]

    var body: some View {
        let tests = program.items(of: .test)
        if !tests.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Milestones", "Meilensteine"))
                HeraCard(padding: Space.medium) {
                    VStack(alignment: .leading, spacing: 0) {
                        if milestones.isEmpty { ForEach(tests) { test in row(test, detail: plan(test), symbol: "flag", isReached: false) } } else {
                            ForEach(milestones) { item in row(item.item, detail: text(item), symbol: symbol(item.state), isReached: isReached(item.state)) }
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: ProgramItem, detail: String, symbol: String, isReached: Bool) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: isReached ? Palette.better : Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(detail).font(.footnote).foregroundStyle(Palette.label)
                if !item.text.isEmpty { Text(item.text).font(.footnote).foregroundStyle(Palette.body) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func plan(_ item: ProgramItem) -> String {
        [goal(item), item.schedule.weekText(in: program), item.schedule.days.title].compactMap { $0 }.joined(separator: " · ")
    }

    private func goal(_ item: ProgramItem) -> String? {
        guard let metric = item.metric, let goal = item.goal else { return nil }
        return "\(metric.title): \(goal.text(metric))"
    }

    private func text(_ item: MilestoneProgress) -> String {
        let day = HeraFormat.day(item.day)
        func value(_ number: Double) -> String { item.item.metric?.text(number) ?? HeraFormat.number(number, decimals: 1) }
        switch item.state {
        case .planned: return [day, goal(item.item)].compactMap { $0 }.joined(separator: " · ")
        case .reached(let when, let number):
            let result = tr("Reached on \(HeraFormat.day(when))", "Erreicht am \(HeraFormat.day(when))")
            return number.map { result + ": " + value($0) } ?? result
        case .measured(let when, let number): return tr("Measured on \(HeraFormat.day(when)): \(value(number))", "Gemessen am \(HeraFormat.day(when)): \(value(number))")
        case .missed: return tr("Was planned for \(day). You can catch up any time.", "War für \(day) geplant. Du kannst es jederzeit nachholen.")
        }
    }

    private func symbol(_ state: MilestoneProgress.State) -> String {
        switch state {
        case .planned: "flag"
        case .reached: "checkmark"
        case .measured: "ruler"
        case .missed: "arrow.uturn.forward"
        }
    }

    private func isReached(_ state: MilestoneProgress.State) -> Bool { if case .reached = state { true } else { false } }
}

/// What the program wants to reach, week by week.
struct ProgramTargetsSection: View {
    let program: Program

    @Environment(AppModel.self) private var app

    var body: some View {
        if !program.targets.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Targets", "Zielwerte"))
                HeraCard(padding: Space.medium) {
                    VStack(spacing: 0) {
                        ForEach(program.targets) { target in
                            if target.id != program.targets.first?.id { Hairline().padding(.leading, 44) }
                            row(target)
                        }
                    }
                }
            }
        }
    }

    private func row(_ target: ProgramTarget) -> some View {
        Button { app.open(.metric(target.metric)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: target.metric.symbol, tint: target.metric.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.summary).font(.subheadline).foregroundStyle(Palette.text)
                    if let weeks = weeks(target) { Text(weeks).font(.footnote).foregroundStyle(Palette.label) }
                    if !target.text.isEmpty { Text(target.text).font(.footnote).foregroundStyle(Palette.label) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func weeks(_ target: ProgramTarget) -> String? { ItemSchedule(weeks: target.weeks, phase: target.phase).weekText(in: program) }
}

/// How the program reacts to you: when, then, and the author's own words.
struct ProgramRulesSection: View {
    let program: Program

    var body: some View {
        if !program.rules.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("How it adapts", "So passt es sich an"), detail: tr("Checked every morning. You can always do it your way.", "Wird jeden Morgen geprüft. Du kannst es immer anders machen."))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        ForEach(program.rules) { rule in
                            if rule.id != program.rules.first?.id { Hairline() }
                            row(rule)
                        }
                    }
                }
            }
        }
    }

    private func row(_ rule: ProgramRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            line(tr("When", "Wenn"), rule.whenText, isStrong: false)
            line(tr("Then", "Dann"), rule.thenText(in: program), isStrong: true)
            if !rule.text.isEmpty { Text(rule.text).font(.footnote).foregroundStyle(Palette.label).padding(.top, 2) }
            if let limit = rule.limitText(in: program) { Text(tr("Only: \(limit)", "Nur: \(limit)")).font(.caption).foregroundStyle(Palette.label) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ word: String, _ text: String, isStrong: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Text(word).font(.caption.weight(.semibold)).foregroundStyle(Palette.accent).frame(minWidth: 40, alignment: .leading)
            Text(text).font(.subheadline.weight(isStrong ? .medium : .regular)).foregroundStyle(Palette.text)
        }
    }
}

/// Short texts to read whenever there is a quiet minute.
struct ProgramReadingSection: View {
    let program: Program

    @State private var opened: String?

    var body: some View {
        let cards = program.items(of: .card)
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Good to know", "Gut zu wissen"))
                HeraCard(padding: Space.medium) {
                    VStack(spacing: 0) {
                        ForEach(cards) { card in
                            if card.id != cards.first?.id { Hairline().padding(.leading, 44) }
                            row(card)
                        }
                    }
                }
            }
        }
    }

    private func row(_ card: ProgramItem) -> some View {
        let isOpen = opened == card.id
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { opened = isOpen ? nil : card.id } } label: {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: card.symbol, tint: ScoreKind.sleep.ink)
                    Text(card.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(card.text).font(.body).foregroundStyle(Palette.body).textSelection(.enabled)
                    if let link = ProgramLink.url(card.link) { Link(tr("Read more", "Mehr lesen"), destination: link).font(.subheadline.weight(.medium)).tint(Palette.accent) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 44)
                .padding(.bottom, Space.medium)
            }
        }
    }
}

/// Only web addresses become links: a program can come from anywhere.
enum ProgramLink {
    static func url(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespaces)), url.scheme?.lowercased() == "https", url.host() != nil else { return nil }
        return url
    }
}

/// Who wrote it, the note that belongs to it, and the file.
struct ProgramSourceSection: View {
    let stored: StoredProgram

    var body: some View {
        let program = stored.program
        VStack(alignment: .leading, spacing: Space.medium) {
            if !program.note.isEmpty {
                Label { Text(program.note).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "info.circle") }
            }
            if !program.author.isEmpty { Text(tr("By \(program.author)", "Von \(program.author)")) }
            if let link = ProgramLink.url(program.link) { Link(tr("Source", "Quelle"), destination: link).font(.footnote.weight(.medium)).tint(Palette.accent) }
            ShareLink(item: ProgramFile(program: program), preview: SharePreview(program.title)) {
                Label(tr("Share this program", "Dieses Programm teilen"), systemImage: "square.and.arrow.up").font(.subheadline.weight(.medium)).frame(minHeight: 28)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .padding(.horizontal, 4)
    }
}
