import SwiftUI
import HeraCore

/// The Health Score and its three parts. It moves over weeks, so there is nothing about today on it.
struct HealthPage: View {
    @Environment(WatchModel.self) private var model
    let health: HeraSnapshot.Health

    /// It is worked out once a day. Only one that is older than yesterday is no longer how things are.
    private var isOlder: Bool { model.today - health.day > 1 }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.small) {
                HealthRing(body: health.body.map(Double.init), mind: health.mind.map(Double.init), soul: health.soul.map(Double.init), value: health.value.map(Double.init),
                           size: 110 * WatchSize.scale, line: 11 * WatchSize.scale)
                    .paler(isOlder)
                VStack(spacing: 0) {
                    if let word = health.word { Text(word).font(.headline).foregroundStyle(Palette.text) }
                    if isOlder {
                        Text(FaceText.asOf(HeraFormat.relativeDay(health.day, today: model.today))).font(.caption2).foregroundStyle(Palette.label)
                    } else if let change = health.change {
                        let signed = HeraFormat.signed(Double(change))
                        Text(tr("\(signed) · 28 d", "\(signed) · 28 T")).font(.caption2).foregroundStyle(Palette.label)
                            .accessibilityLabel(tr("\(signed) in 4 weeks", "\(signed) in 4 Wochen"))
                    }
                }
                VStack(spacing: 6) {
                    row(.body, health.body)
                    row(.mind, health.mind)
                    row(.soul, health.soul)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .besidePageDots()
        }
        .watchTitle(MetricID.healthScore.title)
    }

    private func row(_ pillar: HealthPillar, _ value: Int?) -> some View {
        HStack(spacing: Space.small) {
            // The colour of its part of the ring, as on the iPhone.
            Image(systemName: pillar.symbol).frame(width: 20).foregroundStyle(value == nil ? Palette.label : pillar.ink).accessibilityHidden(true)
            Text(pillar.title).font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            Text(value.map { "\($0)" } ?? "–").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(value == nil ? Palette.label : Palette.text)
                .accessibilityLabel(value.map { "\($0)" } ?? tr("No number yet", "Noch kein Wert"))
        }
        .accessibilityElement(children: .combine)
    }
}
