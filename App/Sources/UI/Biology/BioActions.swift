import SwiftUI
import HeraCore

/// Where a step leads and what its button says. nil for things only living helps with, like wearing the watch.
extension BioCheck.Step {
    var place: AppPlace? {
        switch self {
        case .labReport: .labScan
        case .measure(let metric): .newMeasurement(metric)
        case .questions: .questionnaire
        case .live: nil
        }
    }

    var actionTitle: String {
        switch self {
        case .labReport: tr("Add blood value", "Blutwert eintragen")
        case .measure: tr("Add measurement", "Messung eintragen")
        case .questions: tr("Answer", "Beantworten")
        case .live: ""
        }
    }

    var actionSymbol: String {
        switch self {
        case .labReport: "plus"
        case .measure: "ruler"
        case .questions: "checklist"
        case .live: "applewatch"
        }
    }
}

extension BioGap {
    var step: BioCheck.Step {
        switch action {
        case .measureWaist: .measure(.waist)
        case .measureBloodPressure: .measure(.systolic)
        case .addBloodTest, .completeBloodTest, .repeatBloodTest, .addLipids: .labReport
        case .answerQuestions, .confirmAnswers: .questions
        case .wearWatchAtNight, .wearWatchByDay, .moveOutdoors, .logFood: .live(text)
        }
    }
}

extension BioRow {
    /// Where a row leads: its own page with chips for the rest of its group, the list of blood values, or the questions it comes from.
    func place(in result: BioAgeResult) -> AppPlace {
        guard let page else { return item.id == .phenoAge ? .biomarkers : .questionnaire }
        return .contributor(page, among: result.rows(in: item.group).compactMap(\.page))
    }

    /// nil for answers that have no number of their own, and for the blood test as a whole.
    var page: BioPage? {
        if item.id == .smoking { return BioPage(kind: .smoking, title: title, symbol: item.id.symbol) }
        if let metric = item.id == .bodyComposition ? bodyMetric : metric {
            return BioPage(kind: .metric(metric), title: title, symbol: metric.symbol)
        }
        return BioAgeResult.marker(of: item).map { BioPage(kind: .marker($0), title: title, symbol: item.id.symbol) }
    }

    /// The page of the measure that was used, because only that one shows what the value does to the age.
    private var bodyMetric: MetricID {
        switch item.basis {
        case .bodyFat: .bodyFat
        case .bodyMassIndex: .bodyMassIndex
        default: .waist
        }
    }
}

extension BioDataStatus {
    var tint: Color {
        switch self {
        case .upToDate, .stillGood: Palette.better
        case .calibrating: Palette.info
        case .refreshSuggested: Palette.worse
        case .missing, .notCounted: Palette.label
        }
    }
}

extension BioConfidenceLevel {
    var tint: Color {
        switch self {
        case .strong, .good: Palette.better
        case .fair: Palette.info
        case .tooLow: Palette.label
        }
    }

    /// For the bar and the arc. Words keep `tint`.
    var fill: Color {
        switch self {
        case .strong, .good: Palette.betterFill
        case .fair: Palette.info
        case .tooLow: Palette.axis
        }
    }
}

extension BioPace {
    /// The same border as `BioTexts.paceWord`: "steady" has no colour.
    var isEven: Bool { isSteady || abs(shown - 1) < 0.05 }
    var tint: Color { isEven ? Palette.label : shown < 1 ? Palette.better : Palette.worse }
    var fill: Color { isEven ? Palette.axis : shown < 1 ? Palette.betterFill : Palette.worseFill }
}

/// Years with an arrow and a colour. Fewer years are the good direction here, so an arrow down is green. Next to an arrow the number has no
/// sign; VoiceOver hears it.
struct YearsText: View {
    let years: Double?
    var font: Font = .subheadline.weight(.semibold)

    var body: some View {
        HStack(spacing: 3) {
            if let symbol = YearsText.symbol(years) { Image(systemName: symbol).imageScale(.small) }
            Text(HeraFormat.withoutSign(BioTexts.years(years))).monospacedDigit().contentTransition(.numericText())
        }
        .font(font)
        .foregroundStyle(YearsText.color(years))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BioTexts.years(years))
    }

    static func symbol(_ years: Double?) -> String? {
        guard let years, abs(years) >= 0.05 else { return nil }
        return years < 0 ? "arrow.down" : "arrow.up"
    }

    static func color(_ years: Double?) -> Color {
        guard let years, abs(years) >= 0.05 else { return Palette.label }
        return years < 0 ? Palette.better : Palette.worse
    }

    /// For bars, lines and dots, which need less contrast than words.
    static func fill(_ years: Double?) -> Color {
        guard let years, abs(years) >= 0.05 else { return Palette.axis }
        return years < 0 ? Palette.betterFill : Palette.worseFill
    }
}

/// One thing that makes the number surer: what to do, what it brings, and the button for it.
struct GapRow: View {
    let gap: BioGap

    @Environment(AppModel.self) private var app

    var body: some View {
        if let place = gap.step.place, !app.health.isMirror {
            Button { app.open(place) } label: {
                content(symbol: "chevron.right").contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        } else {
            content(symbol: nil).accessibilityElement(children: .combine)
        }
    }

    private func content(symbol: String?) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: gap.item.symbol, tint: symbol == nil ? Palette.label : Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(gap.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(gap.gainText).font(.footnote).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(Palette.label) }
        }
        .frame(minHeight: 48)
    }
}

/// On the Mac nothing can be typed in, because the Mac shows a copy of the iPhone.
struct MirrorHint: View {
    var body: some View {
        EmptyHint(hera: .explaining, symbol: "iphone",
                  title: tr("Please do this on your iPhone", "Bitte mach das auf deinem iPhone"),
                  message: tr("Your Mac shows a copy of your iPhone. What you enter there appears here by itself.",
                              "Dein Mac zeigt eine Kopie deines iPhones. Was du dort einträgst, erscheint hier von selbst."))
    }
}

/// A sentence with a symbol, for notes and explanations inside a card.
struct NoteLine: View {
    let symbol: String
    let text: String
    var tint: Color = Palette.label

    var body: some View {
        Label {
            Text(text).font(.footnote).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).font(.footnote).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one big button of a card or a step, with a verb and what it does. The words take `onAccent`: the system's white would be too weak on
/// the light accent of the dark mode.
struct PrimaryButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.headline)
        }
        .buttonStyle(.heraMain).controlSize(.large)
    }
}
