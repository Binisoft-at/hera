import Foundation
import Testing
@testable import HeraCore
import HeraBase

@Suite("The sign in the bar")
struct HeraWorkTests {
    @Test("Quick work shows nothing, longer work shows after 0.6 s")
    func appears() {
        var timing = WorkTiming()
        #expect(timing.take(.reading, at: 10) == 10.6 && timing.shown == nil)
        #expect(timing.take(nil, at: 10.3) == nil && timing.take(nil, at: 20) == nil && timing.shown == nil)
        #expect(timing.take(.reading, at: 30) == 30.6)
        #expect(timing.take(.reading, at: 30.6) == nil && timing.shown == .reading)
    }

    @Test("Reading and then calculating is one job, without a flicker in between")
    func bridges() {
        var timing = WorkTiming()
        _ = timing.take(.reading, at: 0)
        _ = timing.take(nil, at: 0.4)
        // The time before the gap counts.
        #expect(timing.take(.calculating(nil), at: 0.65) == nil && timing.shown == .calculating(nil))
        #expect(timing.take(nil, at: 2) == 2.4 && timing.shown == .calculating(nil))
        #expect(timing.take(.reading, at: 2.3) == nil && timing.shown == .reading)
        #expect(timing.take(nil, at: 3) == 3.4 && timing.take(nil, at: 3.4) == nil && timing.shown == nil)
        // A longer gap starts again.
        #expect(timing.take(.reading, at: 5) == 5.6 && timing.shown == nil)
    }

    @Test("What appeared stays long enough to be seen")
    func stays() {
        var timing = WorkTiming()
        _ = timing.take(.reading, at: 0)
        _ = timing.take(.reading, at: 0.6)
        #expect(timing.take(nil, at: 0.7) == 1.4 && timing.shown == .reading)
        #expect(timing.take(nil, at: 1.3) == 1.4 && timing.take(nil, at: 1.41) == nil && timing.shown == nil)
    }

    @Test("Problems and news don't wait, and work that follows takes their place at once")
    func lasting() {
        var timing = WorkTiming()
        #expect(timing.take(.readingFailed, at: 0) == nil && timing.shown == .readingFailed)
        #expect(timing.take(.reading, at: 5) == nil && timing.shown == .reading)
        #expect(timing.take(.news(.update), at: 6) == nil && timing.shown == .news(.update))
    }

    @Test("The ring never runs backwards within one job")
    func forward() {
        var timing = WorkTiming()
        _ = timing.take(.history(done: 40, total: 100), at: 0)
        _ = timing.take(.history(done: 40, total: 100), at: 1)
        _ = timing.take(.history(done: 38, total: 100), at: 2)
        #expect(timing.shown == .history(done: 40, total: 100))
        _ = timing.take(.history(done: 38, total: 120), at: 3)
        #expect(timing.shown == .history(done: 38, total: 120))
        // Another job begins at zero again.
        _ = timing.take(.calculating(0), at: 4)
        #expect(timing.shown == .calculating(0))
        _ = timing.take(.calculating(0.5), at: 5)
        _ = timing.take(.calculating(0.4), at: 6)
        #expect(timing.shown == .calculating(0.5))
        _ = timing.take(.calculating(nil), at: 7)
        #expect(timing.shown == .calculating(nil))
    }

    @Test("Shares stay between 0 and 1, also with nonsense")
    func shares() {
        #expect(HeraWork.history(done: 5, total: 0).share == nil && HeraWork.history(done: 5, total: 0).progressText == nil)
        #expect(HeraWork.history(done: 12, total: 10).share == 1 && HeraWork.history(done: -1, total: 10).share == 0)
        #expect(HeraWork.calculating(1.4).share == 1 && HeraWork.calculating(nil).share == nil && HeraWork.reading.share == nil)
    }

    @Test("The most important thing first")
    func order() {
        func now(isLocked: Bool = false, past: (Int, Int)? = nil, isCalculating: Bool = false, isReading: Bool = false, isReceiving: Bool = false,
                 isComparing: Bool = false, readingFailed: Bool = false, calculatingFailed: Bool = false, news: FullRunReason? = nil) -> HeraWork? {
            HeraWork.current(isLocked: isLocked, past: past.map { (done: $0.0, total: $0.1) }, isCalculating: isCalculating, share: 0.3, isReading: isReading,
                             isReceiving: isReceiving, isComparing: isComparing, readingFailed: readingFailed, calculatingFailed: calculatingFailed, news: news)
        }
        #expect(now() == nil && now(news: .first) == nil && now(news: .serena) == .news(.serena))
        #expect(now(isLocked: true, past: (1, 2), isCalculating: true, isReading: true, news: .update) == .waitingForUnlock)
        #expect(now(past: (1, 2), isCalculating: true, isReading: true) == .history(done: 1, total: 2))
        #expect(now(isCalculating: true, isReading: true) == .calculating(0.3))
        #expect(now(isReading: true, isReceiving: true, readingFailed: true) == .reading)
        #expect(now(isReceiving: true, readingFailed: true) == .receiving)
        #expect(now(readingFailed: true, calculatingFailed: true, news: .update) == .readingFailed)
        #expect(now(calculatingFailed: true, news: .update) == .calculatingFailed)
        // The search for patterns repairs nothing, so a problem stays. News stays too: the search begins while it is being read.
        #expect(now(isComparing: true) == .comparing && now(isComparing: true, news: .first) == .comparing)
        #expect(now(isComparing: true, news: .update) == .news(.update) && now(isComparing: true, calculatingFailed: true) == .calculatingFailed)
        #expect(now(isCalculating: true, isComparing: true) == .calculating(0.3) && HeraWork.comparing.share == nil && !HeraWork.comparing.isProblem)
    }

    @Test("Every state says what it is, in both languages")
    func words() {
        let all: [HeraWork] = [.reading, .history(done: 1_204, total: 3_410), .calculating(nil), .calculating(0.42), .receiving, .waitingForUnlock,
                               .readingFailed, .calculatingFailed, .news(.update), .news(.settled), .news(.serena), .news(.withoutSerena), .news(.withoutNina), .comparing]
        for isGerman in [false, true] {
            HeraLanguage.$forced.withValue(isGerman) {
                #expect(all.allSatisfy { !$0.title.isEmpty && !$0.text.isEmpty })
                #expect(all[1].progressText == (isGerman ? "1.204\u{A0}/\u{A0}3.410 Tage" : "1,204\u{A0}/\u{A0}3,410 days") && all[3].progressText == "42%")
            }
        }
    }
}
