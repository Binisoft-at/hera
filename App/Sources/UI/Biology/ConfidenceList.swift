import SwiftUI
import BinisoftKit
import HeraCore

/// One of the three lists. What needs something comes with a button, what is up to date stays quiet.
struct ConfidenceList: View {
    let area: BioCheckArea
    let checks: [BioCheck]

    @Environment(AppModel.self) private var app

    var body: some View {
        if !checks.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                title
                HeraCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(checks) { check in
                            if check.id != checks.first?.id { Hairline().padding(.vertical, 6) }
                            ConfidenceRow(check: check)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var title: some View {
        if app.health.isMirror {
            SectionTitle(area.title, detail: checks.text)
        } else {
            SectionTitle(area.title, detail: checks.text, actionTitle: actionTitle) { app.open(place) }
        }
    }

    /// The step for the whole list, so nothing depends on finding the small button in a row.
    private var actionTitle: String {
        switch area {
        case .blood: tr("Add blood value", "Blutwert eintragen")
        case .body: tr("Measure", "Messen")
        case .lifestyle: tr("My answers", "Meine Antworten")
        }
    }

    private var place: AppPlace {
        switch area {
        case .blood: .labScan
        case .body: .newMeasurement(nil)
        case .lifestyle: .questionnaire
        }
    }
}

struct ConfidenceRow: View {
    let check: BioCheck

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    /// A quiet word at the end of the row. With very large text it stands below, like everything that needs something.
    private var hasPillAtEnd: Bool { check.status.isCurrent && !typeSize.isAccessibilitySize }

    var body: some View {
        HStack(spacing: Space.small) {
            if let place { Button { app.open(place) } label: { text }.buttonStyle(.plain) } else { text }
            if let step = check.step, let target = step.place, !app.health.isMirror { action(step, target) }
        }
        .frame(minHeight: 48)
    }

    private var place: AppPlace? {
        if let marker = check.marker { return .biomarker(marker) }
        if let metric = check.metric { return .metric(metric) }
        return nil
    }

    /// A value of the blood test is called like on its own page and in the list of lab values.
    private var title: String {
        guard PhenoMarker(rawValue: check.id) != nil, let marker = check.marker else { return check.title }
        return app.store.labLibrary[marker]?.name ?? check.title
    }

    private var text: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: check.symbol, tint: check.status.isCurrent ? Palette.better : Palette.label)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                ShortText(check.detail).font(.footnote).foregroundStyle(Palette.label)
                if !hasPillAtEnd { pill.padding(.top, 2) }
                if case .live(let help)? = check.step { Text(help).font(.footnote).foregroundStyle(Palette.body) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            if hasPillAtEnd { pill }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var pill: some View { Pill(text: check.status.title, symbol: check.status.symbol, tint: check.status.tint) }

    private func action(_ step: BioCheck.Step, _ target: AppPlace) -> some View {
        Button { app.open(target) } label: {
            Image(systemName: step.actionSymbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 44, height: 44)
                .background(Palette.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(step.actionTitle)
        .accessibilityLabel(step.actionTitle + ": " + title)
    }
}

/// When a value counts fully, less, or not at all. The same rules the calculation uses, in plain words.
struct ConfidenceRules: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HeraPage(spacing: Space.section) {
                Text(tr("The fresher and the more complete your data are, the surer the number. A missing value never counts as healthy. It only makes the range wider.",
                        "Je frischer und vollständiger deine Daten sind, desto sicherer ist die Zahl. Ein fehlender Wert zählt nie als gesund. Er macht nur den Bereich breiter."))
                    .font(.body)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.medium)
                section(tr("Blood values", "Blutwerte"), blood)
                NoteLine(symbol: "drop", text: tr("If a few of the nine values are missing, typical ones stand in. Without the RDW, or with too many gaps, the blood test doesn't count.",
                                                  "Fehlen ein paar der neun Werte, springen typische ein. Ohne den RDW oder mit zu vielen Lücken zählt der Bluttest nicht."))
                    .padding(.horizontal, 4)
                section(tr("Values from your watch", "Werte von deiner Uhr"), daily)
                section(tr("Measured by hand", "Selbst gemessen"), measured)
                section(tr("Your answers", "Deine Antworten"), answers)
                words
            }
            .navigationTitle(tr("When a value is up to date", "Wann ein Wert aktuell ist"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 600, minHeight: 520, idealHeight: 680)
        .sheetEdgeColour()
        #endif
    }

    private struct Rule: Identifiable {
        let status: BioDataStatus
        let text: String
        var id: String { status.rawValue }
    }

    private var blood: [Rule] {
        [Rule(status: .upToDate, text: tr("Up to 3 months old. Counts fully.", "Bis 3 Monate alt. Zählt voll.")),
         Rule(status: .stillGood, text: tr("Up to 6 months old. Counts almost fully.", "Bis 6 Monate alt. Zählt fast voll.")),
         Rule(status: .refreshSuggested, text: tr("6 to 12 months old. Counts less every week.", "6 bis 12 Monate alt. Zählt jede Woche weniger.")),
         Rule(status: .missing, text: tr("Never tested, or more than a year ago.", "Nie getestet, oder vor mehr als einem Jahr."))]
    }

    private var daily: [Rule] {
        [Rule(status: .upToDate, text: tr("20 or more of the last 28 days have data. For VO₂max it is 3 estimates in 3 months.",
                                          "20 oder mehr der letzten 28 Tage haben Daten. Bei der VO₂max sind es 3 Schätzungen in 3 Monaten.")),
         Rule(status: .calibrating, text: tr("5 to 19 days. Each further day makes it surer.", "5 bis 19 Tage. Jeder weitere Tag macht es sicherer.")),
         Rule(status: .missing, text: tr("Fewer than 5 days say nothing about habits.", "Weniger als 5 Tage sagen nichts über Gewohnheiten."))]
    }

    private var measured: [Rule] {
        [Rule(status: .upToDate, text: tr("Waist, body fat and weight up to 3 months. Blood pressure also needs readings on 3 days.",
                                          "Taille, Körperfett und Gewicht bis 3 Monate. Beim Blutdruck braucht es dazu Messungen an 3 Tagen.")),
         Rule(status: .stillGood, text: tr("Up to 6 months. Counts a little less every week.", "Bis 6 Monate. Zählt jede Woche etwas weniger.")),
         Rule(status: .refreshSuggested, text: tr("6 to 12 months. A new measurement takes a minute.", "6 bis 12 Monate. Eine neue Messung dauert eine Minute."))]
    }

    private var answers: [Rule] {
        [Rule(status: .upToDate, text: tr("Given or confirmed in the last 6 months.", "In den letzten 6 Monaten gegeben oder bestätigt.")),
         Rule(status: .refreshSuggested, text: tr("Older. They still count, but less. Go through the questions once to confirm them.", "Älter. Sie zählen noch, aber weniger. Geh die Fragen einmal durch, dann sind sie wieder frisch."))]
    }

    private func section(_ title: String, _ rules: [Rule]) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(rules) { rule in
                        VStack(alignment: .leading, spacing: 4) {
                            Pill(text: rule.status.title, symbol: rule.status.symbol, tint: rule.status.tint)
                            Text(rule.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("The four words", "Die vier Wörter"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(StatusTopic.biologicalAgeConfidence.words) { word in
                        ValueRow(title: word.word.text, value: word.range?.text ?? "", note: word.meaning.text)
                    }
                }
            }
        }
    }
}
