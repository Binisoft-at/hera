import SwiftUI
import HeraCore

/// Nutrition: how good the food was, how much of it, and what is still in the body.
struct NutritionPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    private var food: NutritionDay { record.nutrition }

    var body: some View {
        if food.log == .noFood {
            HeraCard {
                EmptyHint(symbol: "fork.knife", title: tr("No food logged", "Kein Essen eingetragen"),
                          message: tr("Log your meals in Nina or in another app that writes to Apple Health. Hera reads them from there.",
                                      "Trag deine Mahlzeiten in Nina oder in einer anderen App ein, die in Apple Health schreibt. Hera liest sie von dort."),
                          actionTitle: tr("See connected apps", "Verbundene Apps ansehen")) { app.open(.apps) }
            }
        } else {
            calories
            MacroCard(macros: food.macros)
            let card = app.scoreCard(.nutrition, in: record)
            MetricReasons(card: card, footnote: food.alcoholText)
            amounts(besides: card)
        }
        water
        CaffeineCard(record: record)
        AlcoholCard(record: record)
        GlucoseCard(day: record.day)
        MetricPanel(tr("Good to know", "Gut zu wissen")) { MetricNote(NutritionAbout.score) }
    }

    // MARK: Calories

    @ViewBuilder private var calories: some View {
        if let eaten = food.calories {
            let target = food.calorieTarget
            MetricPanel(MetricID.calories.title, detail: food.isOver ? nil : tr("So far today", "Heute bisher")) {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Text(MetricID.calories.text(eaten)).font(.title2.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).monospacedDigit()
                    if let target {
                        Text(tr("of \(MetricID.calories.text(target))", "von \(MetricID.calories.text(target))")).font(.subheadline).foregroundStyle(Palette.label)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if let target {
                    MetricAmountBar(value: eaten, end: max(target * 1.25, eaten), tint: ScoreKind.nutrition.ink, target: (target * 0.95)...(target * 1.05))
                    MetricNote(left(eaten, target))
                } else {
                    MetricNote(tr("Hera needs your height, weight and birthday for a target. You find them in the settings.",
                                  "Für ein Ziel braucht Hera deine Größe, dein Gewicht und deinen Geburtstag. Du findest sie in den Einstellungen."))
                }
                if food.netEnergy != nil {
                    Hairline()
                    MetricLink(metric: .netEnergy, value: MetricID.netEnergy.text(food.netEnergy), note: food.netEnergyText)
                }
            }
        }
    }

    /// Neutral words in both directions: a target is a guide, not a limit.
    private func left(_ eaten: Double, _ target: Double) -> String {
        // From the numbers as they are shown, so the subtraction is right for somebody who does it in their head.
        let amount = MetricID.calories.text(abs(target.rounded() - eaten.rounded()))
        if abs(target - eaten) <= target * 0.05 { return tr("On target.", "Im Zielbereich.") }
        if eaten < target {
            return food.isOver ? tr("\(amount) below your target.", "\(amount) unter deinem Ziel.") : tr("\(amount) left until your target.", "Noch \(amount) bis zu deinem Ziel.")
        }
        return tr("\(amount) above your target.", "\(amount) über deinem Ziel.")
    }

    // MARK: Other nutrients

    /// Only what the score doesn't show with its amount already.
    @ViewBuilder private func amounts(besides card: ScoreCard) -> some View {
        let graded = Set(card.rows.filter(\.isAvailable).compactMap(\.metric))
        let shown: [MetricID] = [.fiber, .sugar, .saturatedFat, .sodium, .potassium].filter { food.intake[$0] != nil && !graded.contains($0) }
        if !shown.isEmpty {
            MetricPanel(tr("Other nutrients", "Weitere Nährstoffe")) {
                ForEach(Array(shown.enumerated()), id: \.element) { index, metric in
                    if index > 0 { Hairline() }
                    MetricLink(metric: metric, value: metric.text(food.intake[metric]), note: usual(metric))
                }
            }
        }
    }

    private func usual(_ metric: MetricID) -> String? {
        let from = record.day - 30, to = record.day - 1
        guard let average = app.health[metric].average(from: from, to: to) else { return nil }
        return tr("30-day average: \(metric.text(average))", "30-Tage-Schnitt: \(metric.text(average))")
    }

    // MARK: Water

    private var water: some View {
        MetricPanel(MetricID.water.title, detail: food.waterText, info: NutritionAbout.water) {
            MetricAmountBar(value: food.intake[.water] ?? 0, end: max(food.waterTarget, food.intake[.water] ?? 0), tint: Palette.info)
                .accessibilityElement()
                .accessibilityLabel(MetricID.water.title)
                .accessibilityValue(food.waterText)
            VStack(alignment: .leading, spacing: 0) {
                MetricNote(tr("Water comes from Nina or another app in Apple Health.", "Wasser kommt aus Nina oder einer anderen App in Apple Health."))
                Button(tr("See history", "Verlauf ansehen")) { app.open(.metric(.water)) }.buttonStyle(.borderless).tint(Palette.accent).frame(minHeight: 44)
            }
        }
    }
}

/// Protein, carbs and fat against the plan.
private struct MacroCard: View {
    let macros: MacroSplit
    @Environment(AppModel.self) private var app

    var body: some View {
        if macros.protein != nil || macros.carbs != nil || macros.fat != nil {
            MetricPanel(tr("Protein, carbs and fat", "Eiweiß, Kohlenhydrate und Fett"), info: NutritionAbout.macroBalance) {
                row(.protein, macros.protein, macros.proteinTarget, macros.shares?.protein)
                row(.carbs, macros.carbs, macros.carbsTarget, macros.shares?.carbs)
                row(.fat, macros.fat, macros.fatTarget, macros.shares?.fat)
                if let balance = macros.balance {
                    Hairline()
                    MetricLink(metric: .macroBalance, value: MetricID.macroBalance.text(balance))
                }
            }
        }
    }

    @ViewBuilder private func row(_ metric: MetricID, _ eaten: Double?, _ target: Double?, _ share: Double?) -> some View {
        if let eaten {
            Button { app.open(.metric(metric)) } label: {
                VStack(alignment: .leading, spacing: Space.small) {
                    MetricLine {
                        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                            Text(metric.title).foregroundStyle(Palette.body)
                            if let share { Text(percent(share)).font(.caption).foregroundStyle(Palette.label) }
                        }
                    } number: {
                        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                            Text(amount(metric, eaten, target)).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
                            OpensPage()
                        }
                    }
                    .font(.subheadline)
                    MetricAmountBar(value: eaten, end: max(target ?? eaten, eaten), tint: metric.foodColor, height: 9)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private func percent(_ share: Double) -> String {
        let number = HeraFormat.number(share)
        return tr("\(number)% of the energy", "\(number)\u{00A0}% der Energie")
    }

    private func amount(_ metric: MetricID, _ eaten: Double, _ target: Double?) -> String {
        guard let target else { return metric.text(eaten) }
        return tr("\(HeraFormat.number(eaten)) of \(metric.text(target))", "\(HeraFormat.number(eaten)) von \(metric.text(target))")
    }
}

/// The curve of what is still in the body, the drinks, and what will be left at bedtime.
struct CaffeineCard: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    /// Late drinks of the day before still count in the morning.
    private var doses: [TimedSample] {
        let earlier = app.health.records[record.day - 1]?.caffeineDoses ?? []
        return Array(Set(earlier + record.caffeineDoses)).sorted { $0.start < $1.start }
    }

    private var today: [TimedSample] { record.caffeineDoses.filter { DayKey($0.start, timeZone: record.timeZone) == record.day } }

    var body: some View {
        let doses = doses
        if !doses.isEmpty || (record.values[.caffeine] ?? 0) > 0 {
            MetricPanel(MetricID.caffeine.title, detail: tr("Still in your body, in mg", "Noch in deinem Körper, in mg"), info: CaffeineModel.about) {
                if !doses.isEmpty { chart(doses) }
                MetricFacts(facts: facts)
                if app.isToday, let plan = app.health.tonight.caffeine {
                    MetricNote(plan.bedtimeText(now: Date()))
                    MetricNote(plan.cutOffText(now: Date()))
                    if let limit = plan.limitText { MetricNote(limit) }
                }
                if !today.isEmpty {
                    Hairline()
                    ForEach(Array(today.enumerated()), id: \.offset) { _, dose in
                        ValueRow(title: ClockTime(dose.start, timeZone: record.timeZone).text, value: MetricID.caffeine.text(dose.value))
                    }
                }
            }
        }
    }

    private func chart(_ doses: [TimedSample]) -> some View {
        let start = record.day.start(in: record.timeZone), end = record.day.end(in: record.timeZone), now = Date()
        let line = app.store.person.caffeine.curve(doses, from: start, to: end)
        let top = max(line.map(\.value).max() ?? 0, 60) * 1.15
        let points = line.map { DayCurve.Point(date: $0.start, value: $0.value, isForecast: $0.start > now) }
        return DayCurve(points: points, colors: [MetricID.caffeine.tint], domain: start...end, range: 0...top)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Caffeine in your body through the day", "Koffein in deinem Körper durch den Tag"))
            .accessibilityValue(facts.map { $0.title + " " + $0.value }.joined(separator: ", "))
    }

    private var facts: [MetricFact] {
        var facts = [MetricFact(title: tr("Taken", "Getrunken"), value: MetricID.caffeine.text(record.values[.caffeine] ?? 0))]
        if app.isToday, let plan = app.health.tonight.caffeine {
            facts.append(MetricFact(title: tr("Now", "Jetzt"), value: MetricID.caffeine.text(plan.remaining)))
            // Later than that the sentence below says what is left for the night.
            if plan.bedtime > Date() {
                let time = ClockTime(plan.bedtime, timeZone: record.timeZone).text
                facts.append(MetricFact(title: tr("At bedtime", "Zur Schlafenszeit"), value: MetricID.caffeine.text(plan.atBedtime), detail: tr("at \(time)", "um \(time)")))
            }
        }
        return facts
    }
}

/// Alcohol with what it is linked with in the night that follows.
private struct AlcoholCard: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    var body: some View {
        if let grams = record.values[.alcohol], grams > 0 {
            MetricPanel(MetricID.alcohol.title) {
                MetricLink(metric: .alcohol, title: drinks(grams), value: MetricID.alcohol.text(grams))
                if let effect = Alcohol.effect(grams: grams, weightKg: app.store.person.profile.weightKg) {
                    MetricNote(effect.explanation)
                }
            }
        }
    }

    private func drinks(_ grams: Double) -> String {
        Alcohol.drinks(grams: grams, gramsPerDrink: app.store.person.gramsPerDrink).map(Alcohol.text(drinks:)) ?? MetricID.alcohol.title
    }
}

/// Glucose, only when a sensor or a meter wrote values.
private struct GlucoseCard: View {
    let day: DayKey
    @Environment(AppModel.self) private var app

    var body: some View {
        let shown: [MetricID] = [.glucoseFasting, .glucoseAverage, .glucoseInRange, .glucoseVariability].filter { app.health[$0][day] != nil }
        if !shown.isEmpty {
            MetricPanel(tr("Glucose", "Blutzucker"), info: Glucose.about) {
                ForEach(shown, id: \.self) { metric in MetricLink(metric: metric, value: metric.text(app.health[metric][day])) }
                if Glucose.isWorthMentioning(app.health[.glucoseFasting].dictionary(from: day - 30, to: day), today: day) { MetricNote(Glucose.worthMentioningText) }
            }
        }
    }
}
