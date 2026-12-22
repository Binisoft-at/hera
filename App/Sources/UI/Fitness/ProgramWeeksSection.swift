import SwiftUI
import HeraCore

/// The plan week by week: phases on top, then what is there every day and what only on some days.
struct ProgramWeeksSection: View {
    let program: Program
    let weeks: [ProgramWeekPlan]
    /// The program isn't running: the dates are only what they would be.
    let isPreview: Bool
    @Binding var selection: Int

    @State private var opened: ProgramItem?

    var body: some View {
        if !weeks.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("The plan", "Der Plan"), detail: isPreview ? tr("Week by week, from your first day", "Woche für Woche, ab deinem ersten Tag") : nil)
                if !program.phases.isEmpty { phases }
                if weeks.count > 1 {
                    ChipRow(items: weeks.map(\.number), selection: $selection, title: { (number: Int) -> String in tr("Week \(number)", "Woche \(number)") })
                        .padding(.horizontal, -Space.large)
                }
                if let week = weeks.first(where: { $0.number == selection }) ?? weeks.first { content(week) }
            }
            .animation(.snappy, value: selection)
        }
    }

    // MARK: Phases

    private var phases: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                ForEach(program.phases) { phase in
                    let isCurrent = phase.weeks.contains(selection)
                    Button { selection = phase.weeks.ranges.first?.lowerBound ?? 1 } label: {
                        HStack(alignment: .top, spacing: Space.medium) {
                            Image(systemName: isCurrent ? "largecircle.fill.circle" : "circle").foregroundStyle(isCurrent ? Palette.accent : Palette.label)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(phase.title).font(.subheadline.weight(isCurrent ? .semibold : .regular)).foregroundStyle(Palette.text)
                                    Spacer(minLength: Space.small)
                                    Text(phase.weeks.text).font(.footnote).foregroundStyle(Palette.label)
                                }
                                if !phase.text.isEmpty { Text(phase.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
                            }
                            .multilineTextAlignment(.leading)
                        }
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
    }

    // MARK: One week

    @ViewBuilder private func content(_ week: ProgramWeekPlan) -> some View {
        weekNote(week)
        if !week.everyDay.isEmpty {
            HeraCard(padding: Space.medium) {
                VStack(alignment: .leading, spacing: 0) {
                    heading(tr("Every day", "Jeden Tag"), nil)
                    ForEach(week.everyDay) { item in ProgramItemRow(planned: item, showsState: false, opened: $opened) }
                }
            }
        }
        let days = week.days.filter { !$0.items.isEmpty }
        if !days.isEmpty {
            HeraCard(padding: Space.medium) {
                VStack(alignment: .leading, spacing: Space.small) {
                    ForEach(days) { day in
                        if day.id != days.first?.id { Hairline() }
                        VStack(alignment: .leading, spacing: 0) {
                            heading(HeraFormat.weekday(day.day.weekday), HeraFormat.day(day.day))
                            ForEach(day.items) { item in ProgramItemRow(planned: item, showsState: !isPreview, opened: $opened) }
                        }
                    }
                }
            }
        }
        let extra = program.onDemandItems(week: week.number)
        if !extra.isEmpty {
            HeraCard(padding: Space.medium) {
                VStack(alignment: .leading, spacing: 0) {
                    heading(tr("When you need it", "Bei Bedarf"), nil)
                    ForEach(extra) { item in ProgramPlainRow(item: item, opened: $opened) }
                }
            }
        }
    }

    @ViewBuilder private func weekNote(_ week: ProgramWeekPlan) -> some View {
        if let note = week.week, !note.title.isEmpty || !note.text.isEmpty || note.kind != .normal {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: Space.small) {
                    Text(note.title.isEmpty ? note.kind.title : note.title).font(.headline).foregroundStyle(Palette.text)
                    if note.kind != .normal, !note.title.isEmpty { Pill(text: note.kind.title, symbol: note.kind == .easy ? "leaf.fill" : "flag.checkered", tint: Palette.info) }
                }
                if !note.text.isEmpty { Text(note.text).font(.subheadline).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private func heading(_ title: String, _ detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
            Spacer(minLength: Space.small)
            if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.label) }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A planned item in the week. A tap opens what is written about it.
private struct ProgramItemRow: View {
    let planned: PlannedItem
    let showsState: Bool
    @Binding var opened: ProgramItem?

    var body: some View {
        ProgramRowBody(item: planned.item, detail: detail, note: planned.reason, stateSymbol: showsState ? stateSymbol : nil, stateText: stateText, isAway: isAway, opened: $opened)
    }

    private var detail: String {
        var parts: [String] = []
        if planned.minute != nil || planned.time != .anytime { parts.append(planned.timeText) }
        if let seconds = planned.item.plannedSeconds, seconds > 0 { parts.append(PlanDuration.about(seconds)) }
        if let intensity = planned.item.intensity { parts.append(intensity.title) }
        if !planned.item.amount.isEmpty { parts.append(planned.item.amount) }
        if planned.item.isOptional { parts.append(tr("optional", "freiwillig")) }
        return parts.joined(separator: " · ")
    }

    private var isAway: Bool {
        switch planned.state {
        case .leftOut, .moved, .skipped: true
        case .open, .done, .partly: false
        }
    }

    private var stateSymbol: String? {
        switch planned.state {
        case .open: nil
        case .done: "checkmark.circle.fill"
        case .partly: "circle.lefthalf.filled"
        case .skipped: "xmark.circle"
        case .leftOut: "minus.circle"
        case .moved: "arrow.right.circle"
        }
    }

    private var stateText: String {
        switch planned.state {
        case .open: ""
        case .done: tr("Done", "Erledigt")
        case .partly: tr("Partly done", "Teilweise erledigt")
        case .skipped: tr("Skipped", "Ausgelassen")
        case .leftOut: tr("Off", "Fällt aus")
        case .moved(let day): tr("Moved to \(HeraFormat.weekday(day.weekday))", "Verschoben auf \(HeraFormat.weekday(day.weekday))")
        }
    }
}

/// An item without a day.
private struct ProgramPlainRow: View {
    let item: ProgramItem
    @Binding var opened: ProgramItem?

    var body: some View {
        ProgramRowBody(item: item, detail: [item.kind.title, item.plannedSeconds.map { PlanDuration.about($0) }].compactMap { $0 }.joined(separator: " · "),
                       note: nil, stateSymbol: nil, stateText: "", isAway: false, opened: $opened)
    }
}

private struct ProgramRowBody: View {
    let item: ProgramItem
    let detail: String
    let note: String?
    let stateSymbol: String?
    let stateText: String
    let isAway: Bool
    @Binding var opened: ProgramItem?

    @Environment(AppModel.self) private var app

    private var isOpen: Bool { opened == item }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { opened = isOpen ? nil : item } } label: { line }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityValue(stateText)
                .accessibilityHint(tr("Shows what is written about it", "Zeigt, was dazu geschrieben steht"))
            if isOpen { more.padding(.leading, 44).padding(.bottom, Space.medium) }
        }
    }

    private var line: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: item.symbol, tint: isAway ? Palette.label : Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(isAway ? Palette.label : Palette.text).strikethrough(isAway)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.label) }
                if let note { Text(note).font(.footnote).foregroundStyle(Palette.info).fixedSize(horizontal: false, vertical: true) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            if let stateSymbol {
                Image(systemName: stateSymbol).foregroundStyle(isAway ? Palette.label : Palette.better)
            } else {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
            }
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            if !item.text.isEmpty { Text(item.text) }
            if !item.steps.isEmpty { Text(steps).foregroundStyle(Palette.label) }
            if !item.note.isEmpty { Text(item.note).foregroundStyle(Palette.label) }
            if item.text.isEmpty, item.steps.isEmpty, item.note.isEmpty { Text(item.schedule.dayText).foregroundStyle(Palette.label) }
            if item.kind == .session {
                Button(tr("Open the session", "Einheit öffnen"), systemImage: "play.fill") { app.open(.session(.item(item))) }
                    .font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Palette.body)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Warm up, Round 1, Rest and 4 more".
    private var steps: String {
        let names = item.steps.map { $0.title.isEmpty ? $0.kind.title : $0.title }
        let shown = names.prefix(4).joined(separator: ", ")
        return names.count > 4 ? tr("\(shown) and \(names.count - 4) more", "\(shown) und \(names.count - 4) weitere") : shown
    }
}
