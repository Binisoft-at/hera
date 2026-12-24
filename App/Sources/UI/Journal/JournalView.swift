import SwiftUI
import BinisoftKit
import HeraCore

/// The journal of a day: how you are, what you did, what Hera saw, and what is planned.
struct JournalView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.buddyPresence) private var presence
    @State private var isWriting = false

    var body: some View {
        let day = app.day, page = app.journalDay(day)
        HeraPage(spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.large) {
                BuddyNote(screen: .journal).environment(\.buddyPresence, isWriting ? .quiet : presence)
                if app.isToday, app.journalToday < day { JournalEveningCard(day: app.journalToday) }
                JournalDayHeader(page: page)
                JournalCheckInCard(day: day)
            }
            JournalExperimentCards(day: day)
            JournalQuestions(page: page)
            JournalAutomaticSection(page: page)
            JournalPlanSection(day: day)
            VStack(spacing: Space.medium) {
                JournalNoteCard(day: day, isOpen: $isWriting).id(day)
                chooseButton
            }
        }
        .contentMargins(.top, Space.medium, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { JournalWeekStrip() }
        .navigationTitle(tr("Journal", "Journal"))
        .inlineNavigationTitle()
        .toolbar {
            // On the Mac it stands in the bar of the window.
            #if os(iOS)
            WorkSignItem(isShown: app.workSignal.isShown)
            #endif
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Patterns", "Muster")) { app.open(.insights) }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Choose questions", "Fragen auswählen"), systemImage: "slider.horizontal.3") { app.open(.journalSetup) }
            }
        }
    }

    private var chooseButton: some View {
        Button { app.open(.journalSetup) } label: {
            Label(tr("Choose questions", "Fragen auswählen"), systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Between midnight and 04:00: whoever writes now mostly means the evening before.
private struct JournalEveningCard: View {
    let day: DayKey

    @Environment(AppModel.self) private var app

    var body: some View {
        let evening = HeraFormat.weekday(day.weekday)
        HeraCard(padding: Space.medium, corner: Space.smallCorner) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "moon.stars.fill", tint: Palette.info)
                Text(tr("It's after midnight. Do you want to write about \(evening) evening?",
                        "Es ist nach Mitternacht. Willst du über \(evening)abend schreiben?"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(tr("Open \(evening)", "\(evening) öffnen")) { withAnimation(.snappy) { app.day = day } }
                    .buttonStyle(.hera)
            }
        }
    }
}

/// Which day it is, how far it is answered, and what the answers are for.
private struct JournalDayHeader: View {
    let page: JournalDay

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.small)
                ShortText(page.progress.text, spoken: page.progress.spokenText)
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: page.progress)
            }
            if page.day == DayKey(Date()) {
                Text(InsightMethod.windowNote())
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var title: String {
        let today = DayKey(Date())
        guard page.day < today - 1 else { return HeraFormat.relativeDay(page.day, today: today) }
        return HeraFormat.weekday(page.day.weekday) + ", " + HeraFormat.day(page.day)
    }
}

/// The questions of the day and of the night after it.
private struct JournalQuestions: View {
    let page: JournalDay

    @Environment(AppModel.self) private var app

    var body: some View {
        if page.asked.isEmpty {
            HeraCard {
                EmptyHint(symbol: "checklist", title: tr("No questions yet", "Noch keine Fragen"),
                          message: tr("Choose a few things you would like to understand better. Five to eight are enough.",
                                      "Wähle ein paar Dinge, die du besser verstehen möchtest. Fünf bis acht reichen."),
                          actionTitle: tr("Choose questions", "Fragen auswählen")) { app.open(.journalSetup) }
            }
        } else {
            // An empty group would still leave its gap.
            if !page.daytime.isEmpty || !page.copied.isEmpty || page.copyable > 0 {
                VStack(alignment: .leading, spacing: Space.large) {
                    copying
                    section(.daytime, page.daytime, detail: nil)
                }
            }
            section(.nighttime, page.nighttime, detail: night)
        }
    }

    /// The night belongs to the day it begins on.
    private var night: String {
        let morning = HeraFormat.weekday((page.day + 1).weekday)
        return tr("Night into \(morning)", "Nacht auf \(morning)")
    }

    @ViewBuilder private func section(_ slot: JournalSlot, _ rows: [JournalRow], detail: String?) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                SectionTitle(slot.title, detail: detail)
                JournalCardList(rows: rows) { row in JournalQuestionRow(row: row) }
            }
        }
    }

    @ViewBuilder private var copying: some View {
        let copied = page.copied
        if !copied.isEmpty {
            HeraCard(padding: Space.medium, corner: Space.smallCorner) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "doc.on.doc", tint: Palette.info)
                    Text(copied.count == 1 ? tr("One answer is from yesterday. Is it right?", "Eine Antwort ist von gestern. Stimmt sie?")
                        : tr("\(copied.count) answers are from yesterday. Are they right?", "\(copied.count) Antworten sind von gestern. Stimmen sie?"))
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(copied.count == 1 ? tr("Confirm", "Bestätigen") : tr("Confirm all", "Alle bestätigen")) {
                        withAnimation(.snappy) { app.store.confirm(copied) }
                    }
                    .buttonStyle(.hera)
                }
            }
        }
        if page.copyable > 0 {
            VStack(spacing: 4) {
                Button { withAnimation(.snappy) { app.store.copyYesterday(to: page.day) } } label: {
                    Label(tr("Copy from yesterday", "Von gestern übernehmen"), systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.text)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
                }
                .pressable()
                Text(tr("Only yes and no. They count half until you confirm them.", "Nur Ja und Nein. Sie zählen halb, bis du sie bestätigst."))
                    .font(.caption)
                    .foregroundStyle(Palette.label)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

/// Rows in one card with thin lines between them.
struct JournalCardList<Row: View>: View {
    let rows: [JournalRow]
    @ViewBuilder let content: (JournalRow) -> Row

    var body: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline().padding(.leading, 60) }
                    content(row)
                        .padding(.horizontal, Space.large)
                        .padding(.vertical, 5)
                }
            }
            .padding(.vertical, 3)
        }
    }
}
