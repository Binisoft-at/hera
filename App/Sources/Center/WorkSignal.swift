import SwiftUI
import HeraCore

/// Decides when the sign in the bar is there. Quick work never shows it.
@MainActor
@Observable
final class WorkSignal {
    /// Of its own, so a page only redraws when the sign comes or goes and not with every percent.
    private(set) var isShown = false
    private(set) var shown: HeraWork?
    /// The popover is open. The sign waits for it.
    var isOpen = false { didSet { publish() } }
    /// A made-up state for screenshots, and whether its popover opens by itself.
    private(set) var demo: HeraWork?
    private(set) var opensDemo = false

    @ObservationIgnored private var timing = WorkTiming()
    @ObservationIgnored private var work: HeraWork?
    @ObservationIgnored private var nextLook: Task<Void, Never>?

    func take(_ work: HeraWork?) {
        self.work = work
        look()
    }

    func show(demo: HeraWork, opens: Bool) { (self.demo, opensDemo) = (demo, opens) }

    private func look() {
        nextLook?.cancel()
        // Not the clock on the wall: that one can be changed.
        let now = ProcessInfo.processInfo.systemUptime, next = timing.take(work, at: now)
        publish()
        guard let next else { return }
        nextLook = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next - now))
            guard !Task.isCancelled else { return }
            self?.look()
        }
    }

    private func publish() {
        let new = timing.shown, isShown = new != nil || isOpen
        guard new != shown || isShown != self.isShown else { return }
        withAnimation(.smooth(duration: Motion.standard)) {
            if new != shown { shown = new }
            if isShown != self.isShown { self.isShown = isShown }
        }
    }
}

extension AppModel {
    /// For pulling down. The wheel goes after a moment, and the sign in the bar goes on from there.
    func pulledToRefresh() async {
        Task { await health.refresh() }
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// What is going on right now. nil = nothing worth a sign.
    var work: HeraWork? {
        guard !isSandbox else { return nil }
        if launch.isDemo, let demo = workSignal.demo { return demo }
        var isLocked = false, past: (done: Int, total: Int)?, isReading = health.phase == .starting, readingFailed = false, isReceiving = false
        #if os(iOS)
        if let sync = health.sync {
            isLocked = sync.phase == .waitingForUnlock
            past = sync.past.map { ($0.done, $0.total) }
            isReading = isReading || sync.phase == .readingNew
            readingFailed = sync.hasFailed
        }
        #else
        // An iPhone in another network is nothing to worry about, so a link that broke off has no sign.
        isReceiving = macLink?.state == .working
        #endif
        return HeraWork.current(isLocked: isLocked, past: past, isCalculating: health.isCalculating, share: health.progress, isReading: isReading,
                                isReceiving: isReceiving, isComparing: health.isComparingDays, readingFailed: readingFailed,
                                calculatingFailed: health.hasFailed, news: health.changedScores)
    }
}
