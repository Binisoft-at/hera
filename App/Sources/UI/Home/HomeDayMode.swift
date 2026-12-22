import SwiftUI
import BinisoftKit
import HeraCore

/// Normal, rest day, sick or travelling. It changes the strain target and marks the day in charts.
struct ModePill: View {
    @Environment(AppModel.self) private var app

    /// What counts on this day, also when it was chosen days ago.
    private var choice: DayModeChoice { app.store.dayModes.choice(on: app.day) }

    var body: some View {
        let choice = self.choice
        Menu {
            Section(tr("How is this day?", "Was für ein Tag ist das?")) { item(DayModeChoice(.normal)) }
            Section(app.isToday ? tr("Until you change it", "Bis du es änderst") : tr("From this day on", "Ab diesem Tag")) {
                item(DayModeChoice(.sick))
                item(DayModeChoice(.travel))
            }
            Section(app.isToday ? tr("Only today", "Nur heute") : tr("Only this day", "Nur dieser Tag")) {
                item(DayModeChoice(.rest))
                item(DayModeChoice(.sick, onlyThisDay: true))
                item(DayModeChoice(.travel, onlyThisDay: true))
            }
        } label: {
            label(choice)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Kind of day: \(choice.mode.title)", "Art des Tages: \(choice.mode.title)"))
        .accessibilityValue(duration(choice) ?? "")
        .accessibilityHint(tr("Adjusts today's strain target", "Passt das Ziel für die Belastung an"))
    }

    /// A tick marks what counts now.
    private func item(_ option: DayModeChoice) -> some View {
        let isChosen = Binding<Bool> { choice == option } set: { _ in withAnimation(.snappy) { app.store.setMode(option, on: app.day) } }
        return Toggle(isOn: isChosen) { Label(option.mode.title, systemImage: option.mode.symbol) }
    }

    private func label(_ choice: DayModeChoice) -> some View {
        let isNormal = choice.mode == .normal
        return HStack(spacing: 6) {
            Image(systemName: choice.mode.symbol).imageScale(.small)
            VStack(alignment: .leading, spacing: 0) {
                Text(choice.mode.title)
                if let duration = duration(choice) { Text(duration).font(.caption2) }
            }
            .multilineTextAlignment(.leading)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Palette.label)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isNormal ? Palette.body : Palette.info)
        .padding(.horizontal, Space.medium)
        .padding(.vertical, 3)
        .frame(minHeight: 34)
        .background(isNormal ? Palette.raised : Palette.info.opacity(0.14), in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    /// Only for today: on an earlier day it is history, not something that still goes on.
    private func duration(_ choice: DayModeChoice) -> String? {
        guard app.isToday, choice.mode != .normal else { return nil }
        return choice.goesOn ? tr("until you change it", "bis du es änderst") : tr("only today", "nur heute")
    }
}

/// Two weeks without a word about it: Hera asks once whether somebody is still sick or away, instead of going on silently.
struct ModeQuestionCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.isToday, let mode = app.store.dayModes.question(on: app.day) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: mode.symbol, tint: Palette.info, size: 36)
                        Text(mode == .sick ? tr("Are you still sick?", "Bist du noch krank?") : tr("Are you still travelling?", "Bist du noch auf Reisen?"))
                            .font(.headline)
                            .foregroundStyle(Palette.text)
                    }
                    Text(tr("Every day has counted like this for at least \(DayModes.asksAfter) days. If it ended earlier, open the first normal day and choose “Normal” there.",
                            "Seit mindestens \(DayModes.asksAfter) Tagen zählt jeder Tag so. War es schon früher vorbei, öffne den ersten normalen Tag und wähl dort „Normal“."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.small) { buttons(mode) }
                        VStack(alignment: .leading, spacing: Space.small) { buttons(mode) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private func buttons(_ mode: DayMode) -> some View {
        button(tr("Yes, still", "Ja, noch immer"), DayModeChoice(mode))
        button(tr("No, back to normal", "Nein, wieder normal"), DayModeChoice(.normal))
    }

    private func button(_ title: String, _ choice: DayModeChoice) -> some View {
        Button(title) { withAnimation(.snappy) { app.store.setMode(choice, on: app.day) } }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
    }
}
