import Foundation
import HeraBase
import Testing
@testable import HeraSleep

@Suite("Texts")
struct TextTests {
    typealias F = SleepFixture

    /// Every text the module can show, for a wide range of made-up days, in the current language.
    static func all() -> [String] {
        var texts: [String] = [SleepAbout.score, SleepAbout.need, SleepAbout.bank, SleepAbout.regularity, NutritionAbout.score,
                               NutritionAbout.macroBalance, NutritionAbout.water, CaffeineModel.about, Glucose.about, Glucose.worthMentioningText]
        texts += SleepBand.allCases.map(\.title) + NutritionBand.allCases.map(\.title) + CaffeineLevel.allCases.map(\.title)
        texts += SleepDriver.allCases.flatMap { [$0.title, $0.about] } + NutritionPart.allCases.flatMap { [$0.title, $0.about] }
        texts += Alcohol.Effect.allCases.flatMap { [$0.title, $0.explanation] } + SleepRhythm.Level.allCases.map(\.title)
        texts += SleepNeedParts.Kind.allCases.map(\.title) + CaffeineModel.Speed.allCases.map(\.title)

        let demo = F.demo(nights: 60)
        var nights = Array(SleepEngine.analyse(days: F.days(demo.records, strain: demo.strain), profile: Profile(), timeZone: F.vienna).values)
        let notes = Dictionary(uniqueKeysWithValues: (0..<10).map { offset in
            (F.last - offset, SleepNote(lightsOut: F.at(F.last - offset - 1, "22:00")))
        })
        nights += SleepEngine.analyse(days: F.days(F.nights(20) { 4 + Double($0 % 7) }), notes: notes, profile: Profile(), timeZone: F.vienna).values
        nights += SleepEngine.analyse(days: F.days(F.nights(9) { _ in 9.5 }), profile: Profile(), timeZone: F.vienna).values
        nights += SleepEngine.analyse(days: F.days(F.night(F.last, stages: false)), profile: Profile(), timeZone: F.vienna).values
        nights += SleepEngine.analyse(days: F.days(F.night(F.last, asleep: 1)), profile: Profile(), timeZone: F.vienna).values
        // Nights nobody saw breaks in, some with the time in bed, one with entered minutes awake; early, late and shifted ones.
        let blocks = (0..<8).flatMap { offset -> [SleepSegmentRecord] in
            let night = F.night(F.last - offset), start = night[0].start, end = night[night.count - 1].end
            return [F.record(start, end, .unspecified, F.app)] + (offset % 2 == 0 ? [F.record(start - Double(offset) * 1_200, end, .inBed, F.app)] : [])
        }
        nights += SleepEngine.analyse(days: F.days(blocks), profile: Profile(), timeZone: F.vienna).values
        let entered = SleepNote(lightsOut: F.at(F.last - 1, "22:45"), wokeUp: F.at(F.last, "06:30"), awakeMinutes: 45)
        nights += SleepEngine.analyse(days: [], notes: [F.last: entered], profile: Profile(), timeZone: F.vienna).values
        for (wake, asleep) in [("06:45", 9.5), ("08:30", 9.25), ("05:00", 7.5), ("09:30", 7.5), ("05:15", 6)] {
            let records = F.nights(5, endingOn: F.last - 1) + F.night(F.last, wake: wake, asleep: asleep)
            nights += [SleepEngine.analyse(days: F.days(records), profile: Profile(), timeZone: F.vienna)[F.last]].compactMap { $0 }
        }
        texts.append(SleepInBed(start: F.at(F.last - 1, "22:45"), end: F.at(F.last, "06:30"), sourceName: "iPhone").explanation)
        for night in nights.sorted(by: { $0.wokeUp < $1.wokeUp }) {
            texts += [night.headline, night.need.summary, night.bank.title, night.bank.explanation, night.regularity.explanation]
            texts += SleepNeedParts.Kind.allCases.map(night.need.explanation)
            texts += SleepDriver.allCases.flatMap { [night.text(for: $0).value, night.text(for: $0).explanation] }
        }
        if let plan = SleepEngine.tonight(days: F.days(demo.records), profile: Profile(), now: F.at(F.last, "20:00"), timeZone: F.vienna) {
            texts += [plan.explanation, plan.lateHint(now: plan.lightsOut.addingTimeInterval(3_600)) ?? ""]
        }

        var inputs = [NutritionTests.good(), NutritionTests.poor(), NutritionInput(day: NutritionTests.day, totals: [.protein: 40], log: .over, profile: Profile())]
        for log in FoodDay.allCases {
            for share in [0.1, 0.5, 1.0, 1.4] {
                var input = NutritionTests.good()
                input.log = log
                input.totals = input.totals.mapValues { $0 * share }
                input.totals[.fiber] = 8
                input.totals[.basalEnergy] = 1_700
                inputs.append(input)
                input.profile = Profile()
                input.targets.protein = 100
                input.pattern = nil
                input.freeSugar = nil
                inputs.append(input)
            }
        }
        for day in inputs.map(NutritionEngine.day) {
            texts += [day.headline, day.netEnergyText, day.waterText] + [day.alcoholText].compactMap { $0 }
            texts += NutritionPart.allCases.flatMap { [day.text(for: $0).value, day.text(for: $0).explanation] }
        }
        for doses in [[], [CaffeineTests.dose("08:00", 90)], [CaffeineTests.dose("08:00", 250)], [CaffeineTests.dose("08:00", 450)]] {
            let card = CaffeineModel().day(doses: doses, now: CaffeineTests.at("12:00"), bedtime: CaffeineTests.at("23:00"), timeZone: CaffeineTests.zone)
            texts += [card.bedtimeText(now: CaffeineTests.at("12:00")), card.bedtimeText(now: CaffeineTests.at("23:30")), card.cutOffText(now: CaffeineTests.at("12:00")), card.cutOffText(now: CaffeineTests.at("20:00")), card.limitText ?? "–"]
        }
        return texts
    }

    @Test func bothLanguagesAreComplete() {
        let english = HeraLanguage.$forced.withValue(false) { Self.all() }
        let german = HeraLanguage.$forced.withValue(true) { Self.all() }
        #expect(english.count == german.count && english.count > 1_000)
        #expect(!english.contains { $0.isEmpty } && !german.contains { $0.isEmpty })
        // Sentences differ between the languages; short values like "7h 32m" may be equal.
        for (en, de) in zip(english, german) where en.count > 30 { #expect(en != de) }
        #expect(!english.contains { $0.contains { "äöüßÄÖÜ".contains($0) } })
    }

    @Test func calmAndPlain() {
        let banned = ["caused by", "because of", "diagnos", "disease", "danger", "warning", "verursacht", "wegen ", "krank", " gefähr", "Warnung",
                      ", Sie ", " Ihr ", " Ihre", " nil", "Optional", " nan", " inf", "  ", "Januar", "–."]
        for german in [false, true] {
            for text in HeraLanguage.$forced.withValue(german, operation: Self.all) {
                for word in banned { #expect(!text.contains(word), "\(word) in: \(text)") }
                #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation })
            }
        }
    }

    @Test func examples() throws {
        let night = try #require(SleepEngine.analyse(days: F.days(F.nights(5) { $0 == 0 ? 5 : 7.5 }), profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(night.headline.contains("5h asleep") && night.weakest == .duration)
        let ten = try #require(SleepEngine.analyse(days: F.days(F.nights(9) { $0 == 0 ? 10 : 8 }), profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(ten.band == .excellent && !ten.headline.contains("points"))
        #expect(night.text(for: .duration).explanation.contains("less than"))
        #expect(night.need.summary.hasPrefix("8h base + ") && night.need.summary.hasSuffix(HeraFormat.duration(minutes: Double(night.need.totalMinutes))))
        HeraLanguage.$forced.withValue(true) {
            #expect(night.headline.contains("5h Schlaf") && night.headline.contains("die Dauer"))
            #expect(night.need.summary.contains("Grundbedarf"))
            #expect(SleepDriver.continuity.title == "Durchschlafen")
        }
        #expect(SleepBand(score: 85) == .excellent && SleepBand(score: 70) == .good && SleepBand(score: 55) == .fair && SleepBand(score: 54) == .low)
        #expect(SleepBand(score: .nan) == .low && SleepBand(score: 900) == .excellent)
        #expect(NutritionBand(score: 80) == .excellent && NutritionBand(score: 65) == .good && NutritionBand(score: 50) == .fair && NutritionBand(score: 49.9) == .needsWork)
    }

    @Test func tonightExplainsItself() throws {
        let plan = try #require(SleepEngine.tonight(days: F.days(F.nights(20)), profile: Profile(), now: F.at(F.last, "20:00"), timeZone: F.vienna))
        let out = ClockTime(plan.lightsOut, timeZone: F.vienna).text
        #expect(plan.explanation.contains("lights out is at \(out)"))
        HeraLanguage.$forced.withValue(true) {
            #expect(plan.title(now: plan.wake.addingTimeInterval(-12 * 3_600)) == "Heute Abend" && plan.title(now: plan.wake.addingTimeInterval(-4 * 3_600)) == "Diese Nacht")
        }
        #expect(plan.lateHint(now: plan.lightsOut) == nil && plan.lateHint(now: plan.wake) == nil)
        #expect(plan.lateHint(now: plan.lightsOut.addingTimeInterval(3_600)) != nil)
    }
}
