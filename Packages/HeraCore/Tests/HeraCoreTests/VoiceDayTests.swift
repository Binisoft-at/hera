import Foundation
import Testing
@testable import HeraBuddy
@testable import HeraCore
import HeraBase
import HeraLabs

/// Everything Hera says to the made-up person from morning to night, in every tone and both languages. The same way from the
/// raw data to the words as in the app, so a new number, title or rule can't bring a sentence nobody has checked.
@Suite("A whole day with Hera")
struct VoiceDayTests {
    static let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt
    static let midnight = ISO8601DateFormatter().date(from: "2026-12-14T23:00:00Z") ?? Date()

    /// Hera's knowledge at one hour of the day.
    static func moment(at hour: Double) async throws -> HeraMoment {
        let now = midnight.addingTimeInterval(hour * 3_600), day = DayKey(now, timeZone: zone)
        let world = DemoWorld(now: now, timeZone: zone, count: 60)
        let history = LabHistory(reports: world.reports, engine: LabStatusEngine(library: .shared, person: LabPerson(world.person.profile)))
        let blood = history.bioAgeValues.map { BioBloodValue(marker: $0.markerId, value: $0.canonical, day: $0.day, isFasting: $0.fasting) }
        let inputs = CalculationInputs(person: world.person, answers: world.answers, customFactors: [world.customFactor], modes: world.modes, checkIns: world.checkIns,
                                       strength: world.health.strength, sources: ["theo": now, "finn": now], blood: blood, now: now, timeZone: zone)
        let result = try await DayCalculator(store: MemoryDayStore(days: world.health.days, files: world.files)).run(from: nil, inputs: inputs)
        let record = try #require(result.records.last)
        let clock = Agenda.clock(wake: result.series[.wakeTime], bed: result.series[.bedtime], tonight: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                                 workouts: record.workouts, today: day, timeZone: zone)
        let agenda = Agenda(world.running.map { ActiveProgram(program: $0.program, run: $0.run) }, on: day, today: day, values: [:], clock: clock)
        let labs = world.reports.map(\.id).first.map { history.count(in: $0) }
        return HeraMoment(record: record, series: result.series, profile: world.person.profile, bedtime: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                          forecast: result.tonight.forecast, plan: agenda.plan(timeZone: zone), openQuestions: hour > 21 ? 0 : 3, bioAge: result.bioAge.last,
                          labs: labs.map { HeraMoment.Labs(total: $0.compared, outside: $0.compared - $0.inRange, day: day - 20) }, now: now, timeZone: zone)
    }

    /// One text with what was known when it was said.
    private struct Said: Hashable {
        var text: String
        var isGerman: Bool
        var isCard: Bool
    }

    /// What the chat offers to tap, and what people ask about Hera herself.
    private static func questions(_ german: Bool) -> [String] {
        let tapped = Set(BuddyScreen.hera.flatMap(HeraQuestions.all).map { german ? $0.de : $0.en }).sorted()
        return tapped + (german ? ["Hallo", "Wer bist du?", "Was kannst du?", "Bin ich krank?", "Das stimmt nicht"] : ["Hello", "Who are you?", "What can you do?", "Am I sick?", "That's not right"])
    }

    /// The hours in which something else is on the card, from just after waking up to past bedtime.
    @Test("Every sentence of the day keeps the rules", arguments: [6.75, 8, 12.5, 16, 19.5, 21.75, 23.75])
    func wholeDay(_ hour: Double) async throws {
        let moment = try await Self.moment(at: hour)
        var said = Set<Said>()
        for tone in BuddyTone.allCases {
            for mode in DayMode.allCases {
                var moment = moment
                moment.record.mode = mode
                let home = moment.context(.home, persona: .hera(tone))
                for german in [false, true] {
                    let context = home.on(german: german)
                    let own = [HeraInsights.briefing(context)] + HeraInsights.messages(context)
                        + BuddyScreen.hera.flatMap { [HeraInsights.hint(context.on($0)), HeraInsights.summary(context.on($0))] }
                    let answers = Self.questions(german).map { HeraAnswers.reply(to: $0, context: context, numbers: HelpNumbers(region: "AT")).message }
                    said.formUnion(own.map { Said(text: $0.body, isGerman: german, isCard: true) })
                    said.formUnion(answers.map { Said(text: $0.body, isGerman: german, isCard: false) })
                    for message in own + answers {
                        for line in message.lines where line.feeling == .praise {
                            #expect(line.why.allSatisfy { $0.hasPrefix(HeraFactID.planDone) || $0 == HeraFactID.journalOpen }, "praise for a value: \(line.text)")
                        }
                        #expect(!message.title.contains("!") && message.title.split(separator: " ").count <= 7, "\(message.title)")
                    }
                }
            }
        }
        #expect(said.count > 100)
        let allowed = AllowedNumbers(facts: moment.facts, today: moment.day)
        for item in said {
            let text = item.text
            #expect(NumberGuard.unknownNumbers(in: text, allowed: allowed).isEmpty, "\(text)")
            #expect(WordingGuard.problems(in: text).isEmpty, "\(text)")
            #expect(!text.contains("!") && !text.contains("—") && !text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(text)")
            #expect(!text.contains("  ") && !(item.isGerman && text.contains(" %")), "\(text)")
            if text.count > 60 { #expect(LanguageGuard.isGerman(text) != !item.isGerman, "\(text)") }
            let words = text.split(whereSeparator: \.isWhitespace).count
            // A card has a short heading and about 45 words at most, an answer in the chat may have a few more.
            #expect(words <= (item.isCard ? 52 : 65), "\(words) words: \(text)")
        }
    }
}
