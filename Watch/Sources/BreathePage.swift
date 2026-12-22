import SwiftUI
import WatchKit
import HeraCore

/// Slow breathing led by the wrist: a tap marks every change, so the eyes can stay closed.
struct BreathePage: View {
    @State private var minutes = 3
    @State private var isRunning = false
    /// The exercise that has just ended, until the page is left.
    @State private var breathed: Breathed?
    @Environment(WatchModel.self) private var model

    var body: some View {
        // In a scroll view the page starts below the title instead of behind it. It is as high as the watch, so "Start" is there right away.
        ScrollView {
            if let breathed { end(breathed) } else { start }
        }
        .watchTitle(tr("Breathe", "Atmen"))
        .fullScreenCover(isPresented: $isRunning) { BreatheSession(minutes: minutes, onBreathed: { breathed = $0 }) }
        .onAppear { if model.showsDemoEnd { breathed = Breathed(seconds: 180, isComplete: true) } }
        .onDisappear { if !isRunning { breathed = nil } }
    }

    private var start: some View {
        VStack(spacing: Space.small) {
            Group {
                // Two short lines, so that the smallest watch still shows "Start" without scrolling.
                Text(tr("In for 4 s, out for 6 s.\nThe watch taps along.", "4 s ein, 6 s aus.\nDie Uhr tippt den Takt."))
                    .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center)
                Picker(tr("Length", "Dauer"), selection: $minutes) {
                    ForEach([1, 3, 5, 10], id: \.self) { Text("\($0) min").tag($0) }
                }
                .labelsHidden()
                .frame(height: 44)
            }
            // As far from the edge as the title and "Start", which the system moves in by itself. Closer to it are the dots for the pages.
            .scenePadding(.horizontal)
            Button { isRunning = true } label: {
                Text(tr("Start", "Start")).fontWeight(.semibold).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    /// Finished or stopped early: both are fine, and only the first is something to celebrate.
    private func end(_ breathed: Breathed) -> some View {
        VStack(spacing: Space.small) {
            BuddyFigure(mood: breathed.isComplete ? .celebrating : .resting, size: 64 * WatchSize.scale)
            Text(tr("\(breathed.length) of breathing", "\(breathed.length) geatmet")).font(.headline).foregroundStyle(Palette.text)
            Button { self.breathed = nil } label: {
                Text(tr("Once more", "Noch einmal")).foregroundStyle(Palette.text).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

private struct Breathed {
    var seconds: Double
    /// Breathed until the end that was chosen.
    var isComplete: Bool

    /// "3 min", or "1:20 min" when it was stopped in between.
    var length: String {
        let whole = Int(seconds.rounded()), rest = whole % 60
        return rest == 0 ? "\(whole / 60) min" : "\(whole / 60):\(rest < 10 ? "0" : "")\(rest) min"
    }
}

private struct BreatheSession: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isLuminanceReduced) private var isDimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(WatchModel.self) private var model
    let minutes: Int
    let onBreathed: (Breathed) -> Void

    @State private var start = Date()
    @State private var guide = BreathGuide()

    private var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    var body: some View {
        VStack(spacing: Space.small) {
            // Only the picture. While the display is dimmed the system draws no animation, so nothing may depend on it.
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.2 : 1.0 / 20, paused: isDimmed)) { timeline in
                let moment = BreathGuide.pattern?.moment(at: timeline.date.timeIntervalSince(start))
                ZStack {
                    hearts(isDimmed ? 0.5 : moment?.fullness ?? 0)
                    if !isDimmed {
                        Text(moment?.phase == .exhale ? tr("Out", "Aus") : tr("In", "Ein")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    }
                }
            }
            Text(timerInterval: start...end, countsDown: true)
                .font(.footnote.monospacedDigit()).foregroundStyle(Palette.label).multilineTextAlignment(.center)
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Stop", "Stopp"), systemImage: "xmark") { finish(.stopped) } } }
        .onAppear {
            guard !guide.isRunning else { return }
            start = Date()
            guide.start(at: start, seconds: Double(minutes) * 60) { finish($0) }
        }
        .onDisappear { guide.stop() }
    }

    /// Grows and shrinks with the breath. Without motion the size stays and only the light changes.
    private func hearts(_ fullness: Double) -> some View {
        ForEach(0..<3, id: \.self) { ring in
            HeartShape()
                .fill(ScoreKind.stress.gradient[1].opacity(reduceMotion ? 0.12 + 0.2 * fullness : 0.22))
                .scaleEffect(0.42 + 0.5 * (reduceMotion ? 0.6 : fullness) * (1 - Double(ring) * 0.16))
        }
    }

    /// Only once, whether the time is over, Stop was tapped or the app was left.
    private func finish(_ reason: BreathEnd) {
        guard guide.isRunning else { return }
        guide.stop()
        let last = min(Date(), end), seconds = last.timeIntervalSince(start)
        model.finishedBreathing(from: start, to: last)
        // Who left the app has moved on, and a few seconds are nothing to look back on.
        if reason != .left, seconds >= 30 { onBreathed(Breathed(seconds: seconds, isComplete: reason == .timeIsUp)) }
        WKInterfaceDevice.current().play(.success)
        dismiss()
    }
}

private enum BreathEnd { case timeIsUp, stopped, left }

/// Leads the breath with taps and notices the end by itself, because both have to come while the wrist is down and nothing is drawn.
@MainActor
private final class BreathGuide: NSObject {
    static let pattern = BreathPattern(inhale: 4, exhale: 6)

    private var session: WKExtendedRuntimeSession?
    private var taps: Task<Void, Never>?
    private var onEnd: ((BreathEnd) -> Void)?

    var isRunning: Bool { taps != nil }

    func start(at start: Date, seconds: Double, onEnd: @escaping (BreathEnd) -> Void) {
        self.onEnd = onEnd
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        session.start()
        self.session = session
        taps = Task { [weak self] in
            for change in Self.pattern?.changes(until: seconds) ?? [] {
                let late = await Self.wait(until: start.addingTimeInterval(change.seconds))
                guard !Task.isCancelled else { return }
                // If the watch slept in between, the taps that were missed don't come all at once.
                if late < 1 { WKInterfaceDevice.current().play(change.phase == .exhale ? .directionDown : .directionUp) }
            }
            _ = await Self.wait(until: start.addingTimeInterval(seconds))
            guard !Task.isCancelled else { return }
            self?.onEnd?(.timeIsUp)
        }
    }

    func stop() {
        taps?.cancel()
        taps = nil
        onEnd = nil
        if session?.state == .running { session?.invalidate() }
        session = nil
    }

    /// Returns how many seconds late it is.
    private static func wait(until date: Date) async -> Double {
        let left = date.timeIntervalSinceNow
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        return Date().timeIntervalSince(date)
    }
}

extension BreathGuide: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        // The crown was pressed or another app came to the front: the breathing ends here, not when the page is seen again.
        guard reason == .resignedFrontmost else { return }
        Task { @MainActor [weak self] in self?.onEnd?(.left) }
    }
}
