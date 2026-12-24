import SwiftUI
import HeraCore

/// What Body, Mind or Soul stands on, in the middle of its page.
struct PillarParts: View {
    let pillar: HealthPillar

    @Environment(AppModel.self) private var app

    var body: some View {
        if let standing = app.health.standing?.today?[pillar], !app.store.person.isTooYoungForHealthScore {
            let isLeftOut = app.store.person.health.leftOut.contains(pillar.rawValue)
            PillarCard(standing: standing, isLeftOut: isLeftOut, title: tr("What it stands on", "Worauf er steht"))
            // On the Mac there is nobody who would work it out again.
            if !app.health.isMirror {
                RowCard {
                    HealthSwitch(id: pillar.rawValue, title: tr("Count \(pillar.title) in the total", "\(pillar.title) im Ganzen mitzählen"),
                                 detail: tr("You decide what belongs to your health.", "Du entscheidest, was für dich dazugehört."))
                }
            }
        }
    }
}

/// One of the three with its number and its parts.
struct PillarCard: View {
    let standing: PillarStanding
    let isLeftOut: Bool
    /// On its own page the name and the number already stand at the top.
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if let title { SectionTitle(title) } else { heading }
            RowCard {
                VStack(spacing: 0) {
                    ForEach(standing.parts) { part in
                        if part.id != standing.parts.first?.id { Hairline().padding(.leading, 44) }
                        HealthPartRow(part: part)
                    }
                }
            }
            .opacity(isLeftOut ? 0.6 : 1)
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: standing.id.symbol).foregroundStyle(standing.id.ink).accessibilityHidden(true)
            Text(standing.id.title).foregroundStyle(Palette.text)
            Spacer(minLength: Space.small)
            if isLeftOut {
                Text(tr("Not counted", "Zählt nicht mit")).font(.subheadline).foregroundStyle(Palette.label)
            } else {
                Text(verbatim: standing.value.map { "\(Int($0.rounded()))" } ?? "–").monospacedDigit().foregroundStyle(standing.value == nil ? Palette.label : Palette.text)
                    .accessibilityLabel(standing.value.map { "\(Int($0.rounded()))" } ?? tr("No number yet", "Noch keine Zahl"))
            }
        }
        .font(.title3.weight(.semibold))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A part with its average of six weeks. Opens the page with everything that went in.
struct HealthPartRow: View {
    let part: StandingPart

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let note = part.note(leftOut: app.store.person.health.leftOut)
        Button { app.open(.healthPart(part.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: part.id.symbol, tint: part.value == nil ? Palette.label : part.id.pillar.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.id.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let note { Text(note).font(.caption).foregroundStyle(Palette.label) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                if let value = part.value {
                    HStack(spacing: Space.small) {
                        // Another app's newest number is shown as it is, so it is no average.
                        if part.source == .hera { StatMark(sign: .average).font(.footnote).foregroundStyle(Palette.label) }
                        Text(verbatim: "\(Int(value.rounded()))").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
                    }
                    if !typeSize.isAccessibilitySize { HealthBar(value: value, pillar: part.id.pillar).frame(width: 72) }
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
            }
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.id.title)
        .accessibilityValue([part.value.map { "\(Int($0.rounded()))" }, note].compactMap { $0 }.joined(separator: ", "))
    }
}

extension StandingPart {
    /// Where the number comes from, or why there is none. nil when there is nothing to say.
    func note(leftOut: Set<String>) -> String? {
        if leftOut.contains(id.rawValue) || leftOut.contains(id.pillar.rawValue) { return tr("Not counted", "Zählt nicht mit") }
        if let app = source.app, let day = source.day {
            // Maria's Soul already has the people in it.
            if value == nil { return tr("Part of \(app.name)'s number", "Steckt im Wert von \(app.name)") }
            let today = DayKey(Date())
            return today - day > 1 ? "\(app.name), \(HeraFormat.relativeDay(day, today: today))" : app.name
        }
        return value == nil ? tr("Too little known yet", "Noch zu wenig bekannt") : nil
    }
}

/// 0 to 100 as a line in the colour of its pillar.
struct HealthBar: View {
    let value: Double
    let pillar: HealthPillar

    var body: some View {
        GeometryReader { space in
            Capsule().fill(Palette.track).overlay(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: pillar.gradient, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(space.size.height, space.size.width * min(1, max(0, value / 100))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Whether a part or a pillar counts. What is left out is still shown, only without weight.
struct HealthSwitch: View {
    /// Raw value of `HealthPillar` or `StandingPartID`.
    let id: String
    let title: String
    let detail: String

    @Environment(AppModel.self) private var app

    var body: some View {
        Toggle(isOn: Binding { !app.store.person.health.leftOut.contains(id) } set: { counts in
            app.store.updatePerson { person in
                if counts { person.health.leftOut.remove(id) } else { person.health.leftOut.insert(id) }
            }
        }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(detail).font(.footnote).foregroundStyle(Palette.label)
            }
        }
        .tint(Palette.accent)
        .frame(minHeight: 44)
    }
}
