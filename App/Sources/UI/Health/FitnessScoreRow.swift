import SwiftUI
import HeraCore

/// One row on the Fitness page: George's Fitness Score, or without him Hera's own fitness part. Nothing at all without a number.
struct FitnessScoreRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let shown, !app.store.person.isTooYoungForHealthScore {
            Button { app.open(.healthPart(.fitness)) } label: {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: StandingPartID.fitness.symbol, tint: ScoreKind.strain.ink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shown.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Text(shown.detail).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    Text(verbatim: "\(shown.value)").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
                }
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private var shown: (title: String, value: Int, detail: String)? {
        let today = DayKey(Date())
        if let george = app.health.standing?.fitness {
            let day = today - george.day > 1 ? HeraFormat.relativeDay(george.day, today: today) : nil
            return ("Fitness · George", george.score, [george.band, george.changeText, day].compactMap { $0 }.joined(separator: " · "))
        }
        guard let part = app.health.standing?.today?[.fitness], let value = part.value else { return nil }
        return ("Fitness", Int(value.rounded()), tr("From the last six weeks", "Aus den letzten sechs Wochen"))
    }
}
