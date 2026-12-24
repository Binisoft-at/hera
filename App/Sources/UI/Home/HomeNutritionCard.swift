import SwiftUI
import HeraCore

/// What was eaten and drunk so far. Only shows what was really logged.
struct HomeNutritionCard: View {
    let nutrition: NutritionDay

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HomeSection(title: HomeCard.nutrition.title, detail: score) {
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    Button { app.open(.metric(.nutrition)) } label: {
                        Group {
                            if nutrition.calories == nil { missing } else { food }
                        }
                        .padding(Space.large)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    if !facts.isEmpty {
                        Hairline().padding(.horizontal, Space.large)
                        factGrid.padding(.horizontal, Space.small).padding(.vertical, Space.small)
                    }
                }
            }
        }
    }

    /// "83 · Good", like the other scores of the page.
    private var score: String? {
        nutrition.score.rounded.map { ["\($0)", nutrition.band?.title].compactMap { $0 }.joined(separator: " · ") }
    }

    // MARK: Food

    private var food: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.large)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.page))
        return layout {
            CalorieRing(eaten: nutrition.calories ?? 0, target: nutrition.calorieTarget, size: isLarge ? 140 : 112)
            VStack(alignment: .leading, spacing: Space.medium) {
                macro(.protein, nutrition.macros.protein, nutrition.macros.proteinTarget)
                macro(.carbs, nutrition.macros.carbs, nutrition.macros.carbsTarget)
                macro(.fat, nutrition.macros.fat, nutrition.macros.fatTarget)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func macro(_ metric: MetricID, _ value: Double?, _ target: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let name = Text(metric.title).font(.footnote).foregroundStyle(Palette.body).lineLimit(1)
            // A name that may shrink does so even with room. It only may where it has to.
            ViewThatFits(in: .horizontal) {
                macroLine(metric, value, target) { name.fixedSize() }
                macroLine(metric, value, target) { name.minimumScaleFactor(0.7) }
            }
            .monospacedDigit()
            ShareBar(share: share(value, of: target), colors: ScoreKind.nutrition.gradient)
        }
    }

    private func macroLine(_ metric: MetricID, _ value: Double?, _ target: Double?, @ViewBuilder name: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            name()
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.text(value, withUnit: target == nil)).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text)
                if let target { Text(verbatim: "/ \(metric.text(target))").font(.caption).foregroundStyle(Palette.label) }
            }
            .lineLimit(1)
            .fixedSize()
        }
    }

    private func share(_ value: Double?, of target: Double?) -> Double {
        guard let value, let target, target > 0 else { return 0 }
        return value / target
    }

    private var missing: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: "fork.knife", tint: ScoreKind.nutrition.ink, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(nutrition.headline).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text(tr("What a food app saves in Apple Health shows up here by itself.", "Was eine Ernährungs-App in Apple Health speichert, steht hier von selbst."))
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Water, caffeine, glucose

    private struct Fact: Identifiable {
        let metric: MetricID
        let title: String
        let value: String
        var note: (sign: StatSign, text: String, spoken: String)?
        var id: MetricID { metric }
    }

    private var facts: [Fact] {
        var result: [Fact] = []
        if nutrition.intake[.water] != nil || nutrition.calories != nil {
            result.append(Fact(metric: .water, title: MetricID.water.title, value: nutrition.waterText))
        }
        if app.isToday, let caffeine = app.health.tonight.caffeine, caffeine.total > 0 {
            let time = ClockTime(caffeine.bedtime).text, left = MetricID.caffeine.text(caffeine.atBedtime)
            // What is still in the body, not what was drunk: the timeline below lists the coffees.
            result.append(Fact(metric: .caffeine, title: tr("Caffeine left", "Koffein übrig"), value: MetricID.caffeine.text(caffeine.remaining),
                               note: caffeine.bedtime <= Date() ? nil : (StatSign.bedtime, left, tr("\(left) at \(time)", "\(left) um \(time)"))))
        } else if let total = nutrition.intake[.caffeine], total > 0 {
            result.append(Fact(metric: .caffeine, title: MetricID.caffeine.title, value: MetricID.caffeine.text(total)))
        }
        // Only for people with a glucose sensor or meter.
        if let glucose = app.health[.glucoseAverage][app.day] {
            let inRange = app.health[.glucoseInRange][app.day].map { MetricID.glucoseInRange.text($0) }
            result.append(Fact(metric: .glucoseAverage, title: MetricID.glucoseAverage.title, value: MetricID.glucoseAverage.text(glucose),
                               note: inRange.map { (StatSign.inRange, $0, tr("\($0) in range", "\($0) im Bereich")) }))
        } else if let fasting = app.health[.glucoseFasting][app.day] {
            result.append(Fact(metric: .glucoseFasting, title: MetricID.glucoseFasting.title, value: MetricID.glucoseFasting.text(fasting)))
        }
        return result
    }

    private var factGrid: some View {
        let count = typeSize.isAccessibilitySize ? 1 : max(1, facts.count)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: count), spacing: 4) {
            ForEach(facts) { fact in
                Button { app.open(.metric(fact.metric)) } label: { cell(fact) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func cell(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(fact.title, systemImage: fact.metric.symbol).font(.caption).foregroundStyle(ScoreKind.nutrition.ink)
            ShortText(fact.value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            if let note = fact.note {
                Text("\(note.sign.inline) \(note.text)").font(.caption2).foregroundStyle(Palette.label).monospacedDigit().accessibilityLabel(note.spoken)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(Space.small)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
        .contentShape(.rect)
    }
}

/// Calories eaten compared with what the day should have. More than planned is a full ring, not an alarm.
private struct CalorieRing: View {
    let eaten: Double
    let target: Double?
    let size: CGFloat

    private var share: Double { target.map { $0 > 0 ? min(1, eaten / $0) : 0 } ?? 0 }

    var body: some View {
        ZStack {
            Circle().inset(by: 5.5).stroke(Palette.track, lineWidth: 11)
            if share > 0 {
                Circle()
                    .inset(by: 5.5)
                    .trim(from: 0, to: max(0.004, share))
                    .stroke(ScoreKind.nutrition.ringGradient(filled: share), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(HeraFormat.number(eaten))
                    .font(.system(size: size * 0.22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(target.map { "/ \(HeraFormat.number($0)) kcal" } ?? "kcal")
                    .font(.system(size: size * 0.1, weight: .medium))
                    .foregroundStyle(Palette.label)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, Space.large)
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: eaten)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricID.calories.title)
        .accessibilityValue(target.map { tr("\(MetricID.calories.text(eaten)) of \(MetricID.calories.text($0))", "\(MetricID.calories.text(eaten)) von \(MetricID.calories.text($0))") }
                            ?? MetricID.calories.text(eaten))
    }
}

/// A thin bar for "how much of it".
private struct ShareBar: View {
    let share: Double
    let colors: [Color]

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                if share > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, proxy.size.width * min(1, share)))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
