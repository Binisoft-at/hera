import SwiftUI
import HeraCore

/// What happened, one capsule each: symbol, what it did to the value, and when. A tap opens its page.
struct PhaseChips: View {
    let ribbon: DayRibbon
    let names: [UUID: String]
    /// nil for a phase that leads nowhere from here.
    let action: (DayRibbon.Phase) -> (() -> Void)?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.small) {
                ForEach(ribbon.phases.filter { !$0.isPlanned }) { phase in chip(phase) }
            }
        }
        .scrollIndicators(.never)
        // From edge to edge of the card, the first chip below the start of the line.
        .contentMargins(.horizontal, Space.large, for: .scrollContent)
        .padding(.horizontal, -Space.large)
    }

    @ViewBuilder private func chip(_ phase: DayRibbon.Phase) -> some View {
        let spoken = ribbon.spoken(phase, name: phase.workout.flatMap { names[$0] })
        if let action = action(phase) {
            Button(action: action) { label(phase) }.buttonStyle(.plain).accessibilityLabel(spoken)
        } else {
            label(phase).accessibilityElement(children: .ignore).accessibilityLabel(spoken)
        }
    }

    private func label(_ phase: DayRibbon.Phase) -> some View {
        let from = ClockTime(phase.start, timeZone: ribbon.timeZone).text, to = ClockTime(phase.end, timeZone: ribbon.timeZone).text
        return HStack(spacing: 6) {
            Image(systemName: phase.symbol).font(.footnote.weight(.semibold)).foregroundStyle(ChartInk.symbol(phase.kind))
            Text(ribbon.number(phase)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
            Text(verbatim: "\(from)–\(to)").font(.caption).foregroundStyle(Palette.label)
        }
        .monospacedDigit()
        .fixedSize()
        .padding(.horizontal, Space.medium)
        .padding(.vertical, 4)
        .frame(minHeight: 36)
        .background(Palette.raised, in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
