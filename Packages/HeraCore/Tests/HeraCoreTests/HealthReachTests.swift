import Foundation
import Testing
@testable import HeraCore
import HeraBase

@Suite("What the devices record")
struct HealthReachTests {
    static let today = DayKey(year: 2026, month: 12, day: 10)

    static func reach(_ metrics: [MetricID], daysAgo: Int = 1) -> HealthReach {
        HealthReach(series: Dictionary(uniqueKeysWithValues: metrics.map { ($0, MetricSeries([today - daysAgo: 1])) }), today: today)
    }

    @Test func anIPhoneAlone() {
        let phone = Self.reach([.steps])
        #expect(phone.isPhoneOnly && !phone.hasPulse && !phone.hasSleep)
        let missing = ScoreState.noData(.nothingRecorded)
        HeraLanguage.$forced.withValue(true) {
            #expect(phone.word(.recovery, state: missing) == "Braucht Puls in der Nacht" && phone.word(.sleep, state: .noData(.noSleep)) == "Nacht eintragen")
            #expect(phone.word(.stress, state: missing) == "Braucht einen Puls" && phone.word(.energy, state: missing) == "Braucht einen Puls")
        }
        HeraLanguage.$forced.withValue(false) {
            #expect(phone.word(.recovery, state: missing) == "Needs a pulse at night" && phone.word(.sleep, state: missing) == "Enter the night")
            #expect(phone.word(.stress, state: missing) == "Needs a pulse")
        }
        // Strain works from steps, and a number or a running night needs no other word.
        #expect(phone.word(.strain, state: missing) == nil && phone.word(.nutrition, state: missing) == nil)
        for state in [ScoreState.ready, .provisional, .calibrating(have: 1, need: 3), .noData(.nightRunning), .noData(.notOnThisDevice)] {
            for kind in ScoreKind.allCases { #expect(phone.word(kind, state: state) == nil) }
        }
        // An entered night is sleep, but still no pulse.
        let entered = Self.reach([.steps, .timeAsleep])
        #expect(entered.isPhoneOnly && entered.word(.sleep, state: missing) == nil && entered.word(.recovery, state: missing) != nil)
    }

    @Test func aWatch() {
        let watch = Self.reach([.steps, .daytimeHeartRate, .sleepingHeartRate, .hrv, .timeAsleep])
        #expect(!watch.isPhoneOnly && watch.hasNightPulse)
        for kind in ScoreKind.allCases { #expect(watch.word(kind, state: .noData(.nothingRecorded)) == nil) }
        // Worn by day only.
        let day = Self.reach([.steps, .daytimeHeartRate])
        #expect(!day.isPhoneOnly && day.word(.recovery, state: .noData(.noSleep)) != nil && day.word(.stress, state: .noData(.noHeartRate)) == nil)
    }

    @Test func nothingOrLongAgo() {
        #expect(!Self.reach([]).isPhoneOnly && !Self.reach([]).hasSteps)
        #expect(Self.reach([.steps, .daytimeHeartRate], daysAgo: 40) == Self.reach([]))
    }
}
