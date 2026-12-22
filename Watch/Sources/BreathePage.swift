import SwiftUI
import WatchKit
import HeraCore

/// Slow breathing led by the wrist: a tap marks every change, so the eyes can stay closed.
struct BreathePage: View {
    @State private var minutes = 3
    @State private var isRunning = false

    var body: some View {
        // In a scroll view the page starts below the title instead of behind it. It is as high as the watch, so "Start" is there right away.
        ScrollView {
            VStack(spacing: 6) {
                BuddyFigure(mood: .resting, size: 36 * WatchSize.scale)
                Text(tr("In for 4 s, out for 6 s", "4 s ein, 6 s aus")).font(.footnote).foregroundStyle(.secondary)
                Picker(tr("Length", "Dauer"), selection: $minutes) {
                    ForEach([1, 3, 5, 10], id: \.self) { Text("\($0) min").tag($0) }
                }
                .labelsHidden()
                .frame(height: 40)
                Button { isRunning = true } label: {
                    // White on this light red can hardly be read.
                    Text(tr("Start", "Start")).fontWeight(.semibold).foregroundStyle(.black).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
        }
        .watchTitle(tr("Breathe", "Atmen"))
        .fullScreenCover(isPresented: $isRunning) { BreatheSession(minutes: minutes) }
    }
}

private struct BreatheSession: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isLuminanceReduced) private var isDimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(WatchModel.self) private var model
    let minutes: Int

    @State private var start = Date()
    @State private var guide = BreathGuide()

    private var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    var body: some View {
        VStack(spacing: 6) {
            // Only the picture. While the display is dimmed the system draws no animation, so nothing may depend on it.
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.2 : 1.0 / 20, paused: isDimmed)) { timeline in
                let moment = BreathGuide.pattern?.moment(at: timeline.date.timeIntervalSince(start))
                ZStack {
                    hearts(isDimmed ? 0.5 : moment?.fullness ?? 0)
                    if !isDimmed {
                        Text(moment?.phase == .exhale ? tr("Out", "Aus") : tr("In", "Ein")).font(.title3.weight(.semibold))
                    }
                }
            }
            Text(timerInterval: start...end, countsDown: true)
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Stop", "Stopp"), systemImage: "xmark") { finish() } } }
        .onAppear {
            guard !guide.isRunning else { return }
            start = Date()
            guide.start(at: start, seconds: Double(minutes) * 60) { finish() }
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
    private func finish() {
        guard guide.isRunning else { return }
        guide.stop()
        model.finishedBreathing(from: start, to: min(Date(), end))
        WKInterfaceDevice.current().play(.success)
        dismiss()
    }
}

/// Leads the breath with taps and notices the end by itself, because both have to come while the wrist is down and nothing is drawn.
@MainActor
private final class BreathGuide: NSObject {
    static let pattern = BreathPattern(inhale: 4, exhale: 6)

    private var session: WKExtendedRuntimeSession?
    private var taps: Task<Void, Never>?
    private var onEnd: (() -> Void)?

    var isRunning: Bool { taps != nil }

    func start(at start: Date, seconds: Double, onEnd: @escaping () -> Void) {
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
            self?.onEnd?()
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
        Task { @MainActor [weak self] in self?.onEnd?() }
    }
}
