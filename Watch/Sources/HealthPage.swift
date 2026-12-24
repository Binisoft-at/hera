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
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(MetricID.healthScore.title)
                    .accessibilityValue(MetricID.healthScore.text(health.value.map(Double.init)))
                VStack(spacing: 0) {
                    if let word = health.word { Text(word).font(.headline).foregroundStyle(Palette.text) }
                    if isOlder {
                        Text(FaceText.asOf(HeraFormat.relativeDay(health.day, today: model.today))).font(.caption2).foregroundStyle(Palette.label)
                    } else if let change = health.change {
                        Text(tr("\(HeraFormat.signed(Double(change))) in 4 weeks", "\(HeraFormat.signed(Double(change))) in 4 Wochen")).font(.caption2).foregroundStyle(Palette.label)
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
            Image(systemName: pillar.symbol).frame(width: 20).foregroundStyle(Palette.label).accessibilityHidden(true)
            Text(pillar.title).font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            Text(value.map { "\($0)" } ?? "–").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(value == nil ? Palette.label : Palette.text)
                .accessibilityLabel(value.map { "\($0)" } ?? tr("No number yet", "Noch kein Wert"))
        }
        .accessibilityElement(children: .combine)
    }
}
