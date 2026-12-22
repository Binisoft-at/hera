import SwiftUI
import BinisoftKit
import HeraCore

/// A built-in question: what it means, whether it is asked, the last weeks and what Hera found.
struct FactorPage: View {
    let factor: JournalFactor

    var body: some View {
        Form {
            Section {
                VStack(spacing: Space.medium) {
                    SymbolBadge(symbol: factor.symbol, tint: factor.group.rowTint, size: 60)
                    VStack(spacing: 4) {
                        Text(factor.title.text).font(.title2.weight(.bold)).foregroundStyle(Palette.text)
                        if let note = factor.note?.text { Text(note).font(.subheadline).foregroundStyle(Palette.label) }
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.small)
            }
            .listRowBackground(Color.clear)
            // First, because the mark in the journal leads here.
            FactorFindings(factor: factor)
            Section {
                SettingsValueRow(title: tr("Group", "Gruppe"), value: factor.group.title)
                SettingsValueRow(title: tr("Answer", "Antwort"), value: FactorDraft.Kind(factor.answer).title)
                SettingsValueRow(title: tr("Asked for", "Gefragt für"), value: factor.slot == .automatic ? tr("Filled in by Hera", "Füllt Hera aus") : factor.slot.title)
            }
            .listRowBackground(Palette.card)
            FactorSwitches(factor: factor)
            FactorHistory(factor: factor)
        }
        .formStyle(.grouped)
        .settingsRoom()
        // The symbol stands on the page itself, so the space a form keeps above its first card would only be a hole.
        .contentMargins(.top, Space.small, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(tr("Question", "Frage"))
        .inlineNavigationTitle()
    }
}

/// Asked every day, asked first, and an experiment with it.
struct FactorSwitches: View {
    let factor: JournalFactor

    @Environment(AppModel.self) private var app

    private var isCheckIn: Bool { JournalCatalog.checkIn.contains { $0.id == factor.id } }
    private var isOn: Bool { app.store.isOn(factor) }
    private var isFavourite: Bool { app.store.factorChoices[factor.id]?.isFavourite ?? false }

    var body: some View {
        if isCheckIn {
            Section {
                Button(tr("Open check-in", "Check-in öffnen")) { app.open(.checkIn) }.foregroundStyle(Palette.accent)
            } footer: {
                SettingsFooter(tr("This is part of the morning check-in.", "Das gehört zum Check-in am Morgen."))
            }
            .listRowBackground(Palette.card)
        } else {
            Section {
                if !factor.isAutomatic {
                    Toggle(isOn: Binding { isOn } set: { new in withAnimation(.snappy) { app.store.setOn(new, factor: factor) } }) {
                        Text(tr("Ask every day", "Jeden Tag fragen")).foregroundStyle(Palette.text)
                    }
                    if isOn {
                        Toggle(isOn: Binding { isFavourite } set: { app.store.setFavourite($0, factor: factor) }) {
                            Text(tr("Ask first", "Zuerst fragen")).foregroundStyle(Palette.text)
                        }
                    }
                }
                Button(tr("Make an experiment with it", "Ein Experiment damit machen"), systemImage: "flask") {
                    app.open(.experiment(key: ExperimentDraft.key(factor: factor.id)))
                }
                .foregroundStyle(Palette.accent)
            }
            .tint(Palette.accent)
            .listRowBackground(Palette.card)
            .sensoryFeedback(.selection, trigger: isOn)
        }
    }
}

/// Five weeks of answers as little squares, Monday to Sunday.
struct FactorHistory: View {
    let factor: JournalFactor

    @Environment(AppModel.self) private var app
    @State private var book: JournalBook?

    private static let weeks = 5
    private var today: DayKey { DayKey(Date()) }
    private var first: DayKey { today.weekStart - 7 * (Self.weeks - 1) }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.medium) {
                if let book { grid(book) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            }
            .padding(.vertical, 4)
        } header: {
            SettingsHeader(tr("The last five weeks", "Die letzten fünf Wochen"))
        } footer: {
            SettingsFooter(tr("Filled: yes. Outline: no. Dot: no answer.", "Gefüllt: ja. Umriss: nein. Punkt: keine Antwort."))
        }
        .listRowBackground(Palette.card)
        .task(id: "\(app.health.version)|\(app.store.answers.count)") { book = await app.journalBook(from: first, to: today) }
    }

    private func grid(_ book: JournalBook) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { weekday in
                    Text(HeraFormat.shortWeekday(weekday)).font(.caption2).foregroundStyle(Palette.label).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<Self.weeks, id: \.self) { week in
                HStack(spacing: 6) {
                    ForEach(DayKey.range(first + week * 7, first + week * 7 + 6), id: \.self) { day in
                        square(book.answer(factor.id, on: day)?.value, day: day)
                    }
                }
            }
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
    }

    private func square(_ value: JournalValue?, day: DayKey) -> some View {
        let shape = RoundedRectangle(cornerRadius: Space.small, style: .continuous)
        return ZStack {
            if day <= today {
                if let value {
                    if happened(value) {
                        shape.fill(factor.group.rowTint)
                        if let label = short(value) { Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Palette.card).minimumScaleFactor(0.6).lineLimit(1).padding(2) }
                    } else {
                        shape.strokeBorder(Palette.label.opacity(0.7), lineWidth: 1.5)
                    }
                } else {
                    Circle().fill(Palette.track).frame(width: 6, height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HeraFormat.weekday(day.weekday) + ", " + HeraFormat.day(day))
        .accessibilityValue(factor.text(value))
        .accessibilityHidden(day > today)
    }

    private func happened(_ value: JournalValue) -> Bool {
        switch value {
        case .yes, .time, .scale: true
        case .no: false
        case .amount(let number): number > 0
        }
    }

    private func short(_ value: JournalValue) -> String? {
        switch value {
        case .yes, .no: nil
        case .amount(let number): HeraFormat.number(number, decimals: number == number.rounded() ? 0 : 1)
        case .scale(let step): "\(step)"
        case .time(let time): time.text
        }
    }
}

/// What the search for patterns found about this question.
struct FactorFindings: View {
    let factor: JournalFactor

    @Environment(AppModel.self) private var app

    var body: some View {
        let results = app.health.insights?.findings(for: factor.id) ?? []
        if !results.isEmpty {
            Section {
                ForEach(results) { result in
                    VStack(alignment: .leading, spacing: 6) {
                        InsightTierPill(tier: result.tier)
                        // The same few words as on the page of a number. The whole sentence is on the page of the patterns.
                        Text(InsightText.headline(result, factor)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                        if let brief = InsightText.brief(result, factor) {
                            Text(brief).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                        }
                        if let since = InsightText.since(result, today: DayKey(Date())) {
                            Text(since).font(.caption).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                SettingsHeader(tr("What stood out", "Was aufgefallen ist"))
            } footer: {
                SettingsFooter(tr("A pattern, not proof of a cause.", "Ein Muster, kein Beweis für eine Ursache."))
            }
            .listRowBackground(Palette.card)
        }
    }
}
