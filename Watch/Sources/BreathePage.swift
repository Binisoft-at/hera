import SwiftUI
import WatchKit
import HeraCore

/// Slow breathing led by the wrist: a tap marks every change, so the eyes can stay closed.
struct BreathePage: View {
    @State private var minutes = 3
    @State private var isRunning = false

    var body: some View {
        // In a scroll view the page starts below the title instead of behind it.
        ScrollView {
            VStack(spacing: 8) {
                BuddyFace(mood: .sleeping, size: 40)
                Text(tr("In for 4 s, out for 6 s", "4 s ein, 6 s aus")).font(.footnote).foregroundStyle(.secondary)
                Picker(tr("Length", "Dauer"), selection: $minutes) {
                    ForEach([1, 3, 5, 10], id: \.self) { Text("\($0) min").tag($0) }
                }
                .labelsHidden()
                .frame(height: 44)
                Button(tr("Start", "Start")) { isRunning = true }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(tr("Breathe", "Atmen"))
        .fullScreenCover(isPresented: $isRunning) { BreatheSession(minutes: minutes) }
    }
}

private struct BreatheSession: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchModel.self) private var model
    let minutes: Int
    private static let inhale = 4.0, exhale = 6.0

    @State private var start = Date()
    @State private var keeper = SessionKeeper()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            let phase = elapsed.truncatingRemainder(dividingBy: Self.inhale + Self.exhale)
            let isIn = phase < Self.inhale
            let share = isIn ? phase / Self.inhale : 1 - (phase - Self.inhale) / Self.exhale
            VStack(spacing: 6) {
                ZStack {
                    ForEach(0..<3, id: \.self) { ring in
                        HeartShape()
                            .fill(ScoreKind.stress.gradient[1].opacity(0.22))
                            .scaleEffect(0.42 + 0.5 * share * (1 - Double(ring) * 0.16))
                    }
                    Text(isIn ? tr("In", "Ein") : tr("Out", "Aus")).font(.title3.weight(.semibold))
                }
                Text(remaining(elapsed)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            .onChange(of: isIn) { _, now in WKInterfaceDevice.current().play(now ? .directionUp : .directionDown) }
            .onChange(of: elapsed >= Double(minutes) * 60) { _, isOver in if isOver { finish() } }
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Stop", "Stopp"), systemImage: "xmark") { finish() } } }
        .onAppear { start = Date(); keeper.start() }
        .onDisappear { keeper.stop() }
    }

    private func remaining(_ elapsed: Double) -> String {
        let left = max(0, Int((Double(minutes) * 60 - elapsed).rounded(.up)))
        return String(format: "%d:%02d", left / 60, left % 60)
    }

    private func finish() {
        model.finishedBreathing(from: start, to: Date())
        WKInterfaceDevice.current().play(.success)
        dismiss()
    }
}

/// Keeps the taps coming while the wrist is down.
private final class SessionKeeper: NSObject, WKExtendedRuntimeSessionDelegate {
    private var session: WKExtendedRuntimeSession?

    func start() {
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        session.start()
        self.session = session
    }

    func stop() {
        if session?.state == .running { session?.invalidate() }
        session = nil
    }

    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {}
}
