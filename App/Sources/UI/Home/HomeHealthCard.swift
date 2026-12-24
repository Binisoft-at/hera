import SwiftUI
import HeraCore

/// The Health Score on Home: the ring, its three parts and the first step. It moves over weeks, so it has no place among the rings of the day.
struct HomeHealthCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Always how things stand now, so an earlier day doesn't show it.
        if let history = app.health.standing, let standing = history.today, app.day == DayKey(Date()), !app.store.person.isTooYoungForHealthScore {
            HomeSection(title: MetricID.healthScore.title, detail: standing.word?.title ?? history.waitingText) {
                Button { app.open(.metric(.healthScore)) } label: {
                    HeraCard {
                        VStack(alignment: .leading, spacing: Space.medium) {
                            numbers(standing)
                            if let step = history.steps.first {
                                Hairline()
                                first(step)
                            }
                        }
                    }
                }
                .pressable()
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func numbers(_ standing: HealthStanding) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.large)) : AnyLayout(HStackLayout(spacing: Space.page))
        return layout {
            HealthRing(standing, size: 80, line: 8)
            // The ring says the numbers.
            VStack(spacing: Space.small) { ForEach(HealthPillar.allCases) { pillar in row(pillar, standing[pillar]?.value) } }.accessibilityHidden(true)
        }
    }

    private func row(_ pillar: HealthPillar, _ value: Double?) -> some View {
        HStack(spacing: Space.small) {
            Image(systemName: pillar.symbol).font(.footnote).foregroundStyle(pillar.ink).frame(width: 20)
            HealthBar(value: value ?? 0, pillar: pillar).opacity(value == nil ? 0.3 : 1)
            Text(verbatim: value.map { "\(Int($0.rounded()))" } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(value == nil ? Palette.label : Palette.text).frame(minWidth: 28, alignment: .trailing)
        }
    }

    private func first(_ step: HealthStep) -> some View {
        HStack(spacing: Space.small) {
            Image(systemName: step.part.symbol).font(.footnote).foregroundStyle(step.part.pillar.ink).frame(width: 20).accessibilityHidden(true)
            Text(step.title.text).font(.subheadline).foregroundStyle(Palette.body).multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            Text(HeraFormat.signed(step.gain, decimals: 1)).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Palette.label)
        }
    }
}
