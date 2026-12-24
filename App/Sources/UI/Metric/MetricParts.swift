import SwiftUI
import HeraCore

extension AppModel {
    /// The day's explained score, with the person's own names for the workouts.
    func scoreCard(_ kind: ScoreKind, in record: DayRecord) -> ScoreCard { record.card(kind, workoutNames: workoutNames(record)) }

    func workoutNames(_ record: DayRecord) -> [UUID: String] { Dictionary(record.workouts.map { ($0.id, workoutName($0)) }) { first, _ in first } }
}

/// Hands over the times of a day's meditations. Older results don't have them yet; there the minutes of the day still do, on the iPhone.
struct MindfulReader<Content: View>: View {
    let record: DayRecord
    @ViewBuilder var content: ([DateInterval]?) -> Content

    @Environment(AppModel.self) private var app
    @State private var found: (day: DayKey, parts: [DateInterval])?

    var body: some View {
        content(record.mindful ?? (found?.day == record.day ? found?.parts : nil))
            .task(id: record.day) {
                guard record.mindful == nil, let parts = await app.health.healthDay(record.day)?.mindful, !Task.isCancelled else { return }
                found = (record.day, parts)
            }
    }
}

extension EnvironmentValues {
    /// The metric whose page this is, also after a chip changed it. A row about it leads nowhere, so it has no arrow.
    @Entry var openMetric: MetricID? = nil
}

/// A heading, a card and, behind the info button, two sentences that explain it.
struct MetricPanel<Content: View>: View {
    let title: String
    var detail: String?
    var info: String?
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsInfo = false

    init(_ title: String, detail: String? = nil, info: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.info = info
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                SectionTitle(title, detail: detail)
                if info != nil {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { showsInfo.toggle() } } label: {
                        Image(systemName: showsInfo ? "info.circle.fill" : "info.circle")
                            .foregroundStyle(Palette.label)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // Easy to hit, but not higher than the title beside it.
                    .padding(.vertical, -10)
                    .accessibilityLabel(showsInfo ? tr("Hide explanation", "Erklärung ausblenden") : tr("Explain \(title)", "\(title) erklären"))
                }
            }
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    if showsInfo, let info {
                        MetricNote(info)
                        Hairline()
                    }
                    content
                }
            }
        }
    }
}

extension String {
    /// "7h 52m" stays on one line.
    var keepingTimes: String { replacingOccurrences(of: #"(\d+h) (\d+m)"#, with: "$1\u{00A0}$2", options: .regularExpression) }
}

/// Quiet small text that may take as many lines as it needs.
struct MetricNote: View {
    let text: String
    init(_ text: String) { self.text = text.keepingTimes }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A name and its number on one line. With large text the number goes below the name instead of squeezing it.
struct MetricLine<Name: View, Number: View>: View {
    @ViewBuilder var name: Name
    @ViewBuilder var number: Number

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                name.lineLimit(1)
                Spacer(minLength: Space.small)
                number.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                name
                number
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The small arrow at the end of everything that opens a page.
struct OpensPage: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
    }
}

/// One number with its name below. Used side by side.
struct MetricFact: Identifiable {
    let title: String
    let value: String
    var detail: String?
    var metric: MetricID?
    var id: String { title }
}

/// Facts in as many columns as fit. A fact with a metric opens its page.
struct MetricFacts: View {
    let facts: [MetricFact]
    var minimumWidth: CGFloat = 92
    @Environment(AppModel.self) private var app
    /// The columns get wider with the text, so there are fewer of them and no number is cut off.
    @ScaledMetric(relativeTo: .title3) private var growth: CGFloat = 1

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(minimumWidth * max(growth, 1), 240)), spacing: Space.medium, alignment: .topLeading)],
                  alignment: .leading, spacing: Space.large) {
            ForEach(facts) { fact in
                if let metric = fact.metric {
                    Button { app.open(.metric(metric)) } label: { cell(fact) }.buttonStyle(.plain)
                } else {
                    cell(fact)
                }
            }
        }
    }

    private func cell(_ fact: MetricFact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(fact.value)
                    .font(.title3.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                if fact.metric != nil { OpensPage() }
            }
            Text(fact.title).font(.caption).foregroundStyle(Palette.label)
            if let detail = fact.detail { Text(detail).font(.caption).foregroundStyle(Palette.label) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fact.title)
        .accessibilityValue([fact.value, fact.detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A row that opens a metric's page: name, a word below it, the value and an arrow.
struct MetricLink: View {
    let metric: MetricID
    var title: String?
    let value: String
    var note: String?
    @Environment(AppModel.self) private var app
    @Environment(\.openMetric) private var openMetric

    var body: some View {
        if openMetric == metric {
            row.frame(minHeight: 44)
        } else {
            Button { app.open(.metric(metric)) } label: {
                HStack(spacing: Space.small) {
                    row
                    OpensPage()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var row: some View { ValueRow(title: title ?? metric.title, value: value, symbol: metric.symbol, tint: metric.tint, note: note) }
}

/// A track with an amount, for example calories against the target. The marker shows where the target is.
struct MetricAmountBar: View {
    let value: Double
    /// Right end of the track.
    let end: Double
    let tint: Color
    var target: ClosedRange<Double>?
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                if let target { band(target, width) }
                Capsule().fill(tint).frame(width: value > 0 ? max(height, width * share(value)) : 0)
                // The ends of the target stay visible on top of the amount.
                if let target {
                    edge(share(target.lowerBound), width)
                    edge(share(target.upperBound), width)
                }
            }
            .clipShape(.capsule)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func band(_ target: ClosedRange<Double>, _ width: CGFloat) -> some View {
        let from = share(target.lowerBound), to = share(target.upperBound)
        return Rectangle().fill(tint.opacity(0.4)).frame(width: max(0, width * (to - from))).offset(x: width * from)
    }

    private func edge(_ place: CGFloat, _ width: CGFloat) -> some View {
        Rectangle().fill(Palette.text.opacity(0.7)).frame(width: 1.5).offset(x: min(width * place, max(0, width - 1.5)))
    }

    private func share(_ amount: Double) -> CGFloat {
        guard end > 0, amount.isFinite else { return 0 }
        return CGFloat(min(max(amount / end, 0), 1))
    }
}

/// The panels in the middle of a score's page.
struct MetricScorePanel: View {
    let kind: ScoreKind
    let record: DayRecord

    var body: some View {
        switch kind {
        case .strain: StrainPanel(record: record)
        case .recovery: RecoveryPanel(record: record)
        case .sleep: SleepPanel(record: record)
        case .stress: StressPanel(record: record)
        case .energy: EnergyPanel(record: record)
        case .nutrition: NutritionPanel(record: record)
        }
    }
}

/// Panels for a few metrics that are not a score but say more with one extra picture.
struct MetricExtras: View {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    var body: some View {
        switch metric {
        case .cardioLoad, .muscularLoad, .cardioPoints, .muscularPoints:
            LoadWeeksCard()
        case .sleepBank, .sleepRegularity, .sleepNeed:
            MetricDayReader { record in
                if let night = record.night {
                    switch metric {
                    case .sleepNeed: SleepNeedCard(night: night)
                    case .sleepBank: SleepBankCard(night: night)
                    default: SleepRhythmCard(night: night)
                    }
                }
            }
        case .deepMinutes, .remMinutes, .coreMinutes, .awakeMinutes:
            MetricDayReader { record in
                if let night = record.night { SleepStagesCard(night: night) }
            }
        case .caffeine:
            MetricDayReader { record in CaffeineCard(record: record) }
        case .systolic, .diastolic:
            BloodPressureCard()
        case .macroBalance:
            FoodSplitCard()
        case .netEnergy:
            EatenBurnedCard()
        default:
            EmptyView()
        }
    }
}
