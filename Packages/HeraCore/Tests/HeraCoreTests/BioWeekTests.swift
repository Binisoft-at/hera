import Foundation
import Testing
@testable import HeraCore

@Suite("The weeks of a value")
struct BioWeekTests {
    static let today = DayKey(year: 2026, month: 12, day: 14)
    static let man = Profile(birthDay: DayKey(year: 1986, month: 3, day: 4), sex: .male, heightCm: 180)

    static func inputs(steps: Double? = 8_000, waist: Double? = 88, weight: Double? = nil, grams: Double? = nil) -> BioInputs {
        var inputs = BioInputs(birthDay: man.birthDay, sex: .male, heightCm: 180, daysWithData: 300)
        let end = today - 1
        inputs.sleepHours = BioSample(7.2, count: 28, lastDay: end)
        inputs.sleepRegularity = BioSample(81, count: 28, lastDay: end)
        inputs.stepsPerDay = steps.map { BioSample($0, count: 28, lastDay: end) }
        inputs.zoneMinutesPerWeek = BioZoneMinutes(zone2: 120, zone3: 40, zone45: 15)
        inputs.zoneDays = 28
        inputs.restingHeartRate = BioSample(56, count: 28, lastDay: end)
        inputs.vo2Max = BioSample(45, count: 9, lastDay: end)
        inputs.waistCm = waist.map { BioMeasurement($0, on: today - 400) }
        inputs.weightKg = weight.map { BioMeasurement($0, on: today - 400) }
        inputs.alcoholGramsPerDay = grams.map { BioSample($0, count: 28, lastDay: end) }
        // Without it there is not enough for a number in some of the weeks.
        inputs.answers[.smoking] = .choice("never", on: today - 420)
        return inputs
    }

    /// One result a week, the newest on `today`.
    static func history(_ weeks: [BioInputs?]) -> [BioAgeResult] {
        weeks.enumerated().compactMap { index, inputs in
            inputs.map { BioAgeEngine.evaluate($0, on: today - 7 * (weeks.count - 1 - index)) }
        }
    }

    private func line(_ id: String, _ history: [BioAgeResult], _ range: ChartRange = .year, grams: Double = 14) throws -> BioWeekLine {
        let result = try #require(history.last), row = try #require(result.allRows.first { $0.id == id })
        return BioWeekLine(row, of: result, in: history, range: range, gramsPerDrink: grams)
    }

    @Test("One point a week with the stored value and the stored years")
    func points() throws {
        let history = Self.history((0..<60).map { Self.inputs(steps: 3_000 + Double($0) * 150) })
        #expect(history.allSatisfy { $0.hasNumber })
        for (range, count) in [(ChartRange.quarter, 13), (.half, 26), (.year, 52)] {
            let line = try line("steps", history, range)
            #expect(line.points.count == count && line.points.last?.week == Self.today)
            #expect(line.points.allSatisfy { $0.week >= line.from && $0.week <= line.to && $0.segment == 0 })
        }
        let line = try line("steps", history)
        for point in line.points {
            let row = try #require(history.first { $0.week == point.week }?.allRows.first { $0.id == "steps" })
            #expect(point.value == row.value && point.years == row.years)
        }
        #expect(line.points.first?.tone == .low && line.points.last?.tone == .good)
        #expect(line.axis.count == 4 && line.axis[0] <= 3_000 && line.axis[3] >= 11_850 && (line.axis[0]...line.axis[3]).contains(line.typical ?? 0))
        #expect(BioWeekLine.ranges == [.quarter, .half, .year])
    }

    @Test("A sign stands once per stretch, not on every week")
    func signs() throws {
        let line = try line("steps", Self.history((0..<60).map { Self.inputs(steps: 3_000 + Double($0) * 150) })), signs = line.signs
        #expect(signs.contains(Self.today) && signs.count == 3)
        // Older, typical, younger: each kind is named, always on its last week.
        #expect(Set(line.points.filter { signs.contains($0.week) }.map(\.tone)).count == 3)
        for (point, next) in zip(line.points, line.points.dropFirst()) { #expect(signs.contains(point.week) == (point.tone != next.tone)) }
        #expect(try self.line("steps", Self.history([Self.inputs()])).signs == [Self.today])
    }

    @Test("Weeks later than the page and weeks without a value stay out")
    func gaps() throws {
        let history = Self.history([Self.inputs(), nil, Self.inputs(), Self.inputs(steps: nil), Self.inputs(), Self.inputs()])
        let line = try line("steps", history)
        #expect(line.points.map(\.segment) == [0, 1, 2, 2])
        let earlier = history[1], row = try #require(earlier.allRows.first { $0.id == "steps" })
        #expect(BioWeekLine(row, of: earlier, in: history, range: .year).points.count == 2)
    }

    @Test("A waist and a BMI are never on the same line")
    func units() throws {
        let history = Self.history([Self.inputs(waist: nil, weight: 80), Self.inputs(), Self.inputs(waist: 86)])
        let line = try line("bodyComposition", history)
        #expect(line.points.count == 2 && line.amount.unit == .waistToHeight)
        #expect(line.axis.count == 4 && Set(line.axis.map(line.axisText)).count == 4)
    }

    @Test("Alcohol is told in drinks of the own glass, with the grams behind it")
    func drinks() throws {
        let history = Self.history([Self.inputs(grams: 10), Self.inputs(grams: 10)])
        let line = try line("alcohol", history, grams: 20), row = try #require(history.last?.allRows.first { $0.id == "alcohol" })
        #expect(row.text(gramsPerDrink: 20) == "3.5 drinks a week" && row.text(gramsPerDrink: 14) == "5 drinks a week" && row.text(gramsPerDrink: 0) == "5 drinks a week")
        #expect(line.amount.grams(row.value) == "70\u{00A0}g of pure alcohol a week, one drink is 20\u{00A0}g")
        let last = try #require(line.points.last)
        #expect(line.text(last).hasPrefix("3.5 drinks a week, "))
        #expect(line.axis.map(line.axisText).first == "0" && !line.axis.map(line.axisText).contains { $0.contains("g") })
        let result = try #require(history.last), scale = try #require(BioScale.of(.alcohol, in: result, gramsPerDrink: 20))
        #expect(scale.lines.allSatisfy { !$0.text.contains("g a day") } && scale.lines.contains { $0.text.hasSuffix("drinks a week") })
        HeraLanguage.$forced.withValue(true) {
            #expect(row.text(gramsPerDrink: 70) == "1 Getränk pro Woche" && row.typicalText == "kein Alkohol" && row.typicalNote == nil)
            #expect(Alcohol.weekText(drinks: 0) == "Kein Alkohol" && Alcohol.text(drinks: 12.4) == "12 Getränke" && Alcohol.text(drinks: 2.5) == "2,5 Getränke")
        }
        let lever = BioImprovement(step: .lessAlcohol, item: .alcohol, years: -0.5, from: 20, to: 10)
        #expect(lever.text(gramsPerDrink: 14) == "Less alcohol: 5 instead of 10 drinks a week")
        let stop = BioImprovement(step: .lessAlcohol, item: .alcohol, years: -0.1, from: 7, to: 0)
        HeraLanguage.$forced.withValue(true) {
            #expect(lever.text(gramsPerDrink: 20) == "Weniger Alkohol: 3,5 statt 7 Getränke pro Woche")
            #expect(stop.text(gramsPerDrink: 14) == "Weniger Alkohol: 0 statt 3,5 Getränke pro Woche")
        }
        #expect(BioImprovement(step: .moreSteps, item: .steps, years: -0.5, from: 1, to: 2).text(gramsPerDrink: 14) == "Walk 2,000 more steps a day")
    }

    @Test("Every step to less alcohol names two different numbers, and today's is the one of the other pages", arguments: [14.0, 20])
    func levers(_ glass: Double) throws {
        var found = 0
        for grams in stride(from: 12.0, through: 90, by: 6.5) {
            let result = try #require(Self.history([Self.inputs(grams: grams)]).last)
            guard let lever = BioAgeEngine.improvements(for: result, limit: 9).first(where: { $0.step == .lessAlcohol }) else { continue }
            found += 1
            let words = lever.text(gramsPerDrink: glass), row = try #require(result.allRows.first { $0.id == "alcohol" })
            // The number before the step is the one on every other page.
            #expect(words.hasSuffix(" instead of " + row.text(gramsPerDrink: glass)), "\(words)")
            #expect(Alcohol.weekText(drinks: lever.from * 7 / glass) != Alcohol.weekText(drinks: lever.to * 7 / glass))
        }
        #expect(found > 5)
    }

    @Test("A week without a Biological Age has the value but no years")
    func beforeTheFirstNumber() throws {
        var first = BioInputs(birthDay: Self.man.birthDay, sex: .male, heightCm: 180, daysWithData: 9)
        first.stepsPerDay = BioSample(11_000, count: 9, lastDay: Self.today - 8)
        let history = Self.history([first, Self.inputs()])
        #expect(!history[0].hasNumber && history[1].hasNumber)
        #expect(history[0].allRows.first { $0.id == "steps" }?.years != nil)
        let line = try line("steps", history), point = try #require(line.points.first)
        #expect(line.points.count == 2 && point.value == 11_000 && point.years == nil && point.tone == nil)
        #expect(line.points.last?.years != nil && line.summary.contains(BioDataStatus.notCounted.title))
    }

    @Test("Labels of the axis are never the same twice", arguments: ["sleepDuration", "sleepRegularity", "steps", "zones23", "zones45", "vo2max", "restingHR"])
    func axis(_ id: String) throws {
        let line = try line(id, Self.history([Self.inputs(), Self.inputs()]))
        #expect(line.axis.count == 4 && Set(line.axis.map(line.axisText)).count == 4, "\(line.axis.map(line.axisText))")
        #expect(!line.summary.isEmpty)
    }

    @Test("A page without a value still shows what one would mean")
    func empty() throws {
        let result = BioAgeEngine.evaluate(Self.inputs(waist: nil), on: Self.today)
        for metric in [MetricID.waist, .gripStrength, .systolic, .alcohol] {
            let scale = try #require(BioScale.of(metric, in: result), "\(metric)")
            #expect(scale.row.value == nil && scale.row.years == nil && scale.lines.count > 1, "\(metric)")
            #expect(result.peers(of: scale.row) != nil && result.window(of: scale.row) == nil)
        }
        // With a weight the BMI counts, so the scale is on its page and not on the one of the weight.
        let weighed = BioAgeEngine.evaluate(Self.inputs(waist: nil, weight: 80), on: Self.today)
        #expect(BioScale.of(.bodyMassIndex, in: weighed)?.row.value != nil && BioScale.of(.weight, in: weighed) == nil && BioScale.of(.waist, in: weighed) == nil)
    }
}
