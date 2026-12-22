import SwiftUI
import HeraCore

/// The days as small capsules with what you did, and what a program plans for the next ones. Swipe it and the day in the middle
/// is chosen; a tap does the same. The Mac shows a plain row.
struct FitnessDayStrip: View {
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 92
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 46

    /// The day in the middle of the strip.
    @State private var middle: DayKey?

    private static let past = 180
    /// A few days ahead, so today isn't at the edge.
    private static let ahead = 3

    #if os(macOS)
    /// A window isn't swiped: it shows as many whole days as fit, and a click chooses one. So nothing is cut off at the edge.
    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 6) {
                ForEach(shown(max(7, Int(proxy.size.width / (width + 18)))), id: \.self) { day in capsule(day) }
            }
        }
        .frame(height: height)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Up to three days ahead. A day from long ago stands in the middle.
    private func shown(_ count: Int) -> [DayKey] {
        let last = min(DayKey(Date()) + Self.ahead, app.day + count / 2)
        return DayKey.range(last - (count - 1), last)
    }
    #else
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8)).foregroundStyle(Palette.text).accessibilityHidden(true)
            GeometryReader { proxy in
                strip(margin: max(0, (proxy.size.width - width) / 2))
            }
            .frame(height: height)
        }
        // The strip runs to the edges of the window, the page around it has a margin.
        .padding(.horizontal, -Space.large)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sensoryFeedback(.selection, trigger: app.day)
    }

    private var days: [DayKey] {
        let today = DayKey(Date())
        return DayKey.range(min(today - Self.past, app.day - 30), today + Self.ahead)
    }

    private func strip(margin: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(days, id: \.self) { day in capsule(day) }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.never)
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $middle, anchor: .center)
        // Only for the start: with a new width the strip would jump back to its end.
        .defaultScrollAnchor(.trailing, for: .initialOffset)
        .onScrollPhaseChange { _, phase in if phase == .idle { settle() } }
        .onAppear { middle = app.day }
        .onChange(of: app.day) { _, day in
            guard middle != day else { return }
            withAnimation(.snappy) { middle = day }
        }
        .task(id: margin) { await center() }
    }

    /// A new width, for example of a turned iPad, moves the middle away from the chosen day.
    private func center() async {
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        // The same value again would not move anything.
        middle = nil
        try? await Task.sleep(for: .milliseconds(20))
        guard !Task.isCancelled else { return }
        middle = app.day
    }

    /// The strip has come to rest: its middle is the new day. Days that haven't happened yet slide back.
    private func settle() {
        guard let middle, middle != app.day else { return }
        let today = DayKey(Date())
        if middle <= today { app.day = middle; return }
        if app.day == today { withAnimation(.snappy) { self.middle = today } } else { app.day = today }
    }
    #endif

    @ViewBuilder private func capsule(_ day: DayKey) -> some View {
        let today = DayKey(Date())
        let content = FitnessDayCapsule(day: day, isSelected: day == app.day, isToday: day == today, isAhead: day > today, activity: activity(day, today: today))
            #if os(macOS)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            #else
            .frame(width: width, height: height)
            #endif
        if day > today {
            // Nothing to open yet. A disabled button would fade the plan until nobody can read it.
            content
        } else {
            Button { app.day = day } label: { content }
                .buttonStyle(.plain)
                // One request reads the week before and after, so every seventh day is enough.
                .onAppear { if day.weekday == 4 || day == app.day { _ = app.health.record(day) } }
        }
    }

    private func activity(_ day: DayKey, today: DayKey) -> FitnessDayCapsule.Activity {
        if day > today { return plan(for: day) ?? .unknown }
        guard let record = app.health.records[day] else { return .unknown }
        let kinds = record.workouts.map(\.kind)
        if let first = kinds.first { return .workouts(first, count: kinds.count) }
        if day == today { return ticked(on: day) ?? plan(for: day) ?? .open }
        return record.isEmpty ? .unknown : .rest
    }

    /// The training of the day, when the person ticked it off and no workout was recorded. nil while something of it is still open.
    private func ticked(on day: DayKey) -> FitnessDayCapsule.Activity? {
        let training = app.agenda(on: day).items.filter { $0.item.isTraining }
        guard let done = training.first(where: { $0.state == .done }),
              !training.contains(where: { $0.state == .open || $0.state == .partly }) else { return nil }
        return .ticked(done.item.title, symbol: done.item.symbol)
    }

    /// What a training program has in mind for a day. nil without one.
    private func plan(for day: DayKey) -> FitnessDayCapsule.Activity? {
        switch app.agenda(on: day).training {
        case .session(let title, let symbol, _): .planned(title, symbol: symbol)
        case .rest: .plannedRest
        case nil: nil
        }
    }
}

/// Weekday, date and what happened. The symbol says it, the small number counts more than one workout.
private struct FitnessDayCapsule: View {
    enum Activity: Equatable {
        case workouts(ActivityKind, count: Int)
        case rest
        /// Today, with nothing done and nothing planned.
        case open
        /// Today or a coming day in a training program.
        case planned(String, symbol: String)
        case plannedRest
        /// Today, ticked off without a recorded workout.
        case ticked(String, symbol: String)
        /// In the future without a plan, or nothing was recorded.
        case unknown
    }

    let day: DayKey
    let isSelected: Bool
    let isToday: Bool
    let isAhead: Bool
    let activity: Activity

    @ScaledMetric(relativeTo: .caption) private var ring: CGFloat = 22

    var body: some View {
        VStack(spacing: 5) {
            Text(HeraFormat.shortWeekday(day.weekday)).font(.caption2.weight(.medium)).foregroundStyle(isSelected ? Palette.card : Palette.label)
            Text(verbatim: "\(day.dayOfMonth)").font(.headline).foregroundStyle(isSelected ? Palette.card : isAhead ? Palette.label : Palette.text)
                .monospacedDigit()
            symbol.frame(minHeight: 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isSelected ? Palette.text : Palette.card, in: .capsule)
        .overlay { if isToday, !isSelected { Capsule().strokeBorder(Palette.accent, lineWidth: 1.5) } }
        .opacity(activity == .unknown && !isSelected && !isAhead ? 0.6 : 1)
        .contentShape(.capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(traits)
    }

    private var traits: AccessibilityTraits {
        if isAhead { return [] }
        return isSelected ? [.isSelected, .isButton] : .isButton
    }

    @ViewBuilder private var symbol: some View {
        switch activity {
        case .workouts(let kind, let count):
            Image(systemName: kind.symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(isSelected ? Palette.card : ScoreKind.strain.ink)
                .overlay(alignment: .topTrailing) { if count > 1 { badge(count) } }
        case .rest: Image(systemName: "zzz").font(.caption.weight(.semibold)).foregroundStyle(isSelected ? Palette.card : Palette.label)
        case .open: Image(systemName: "circle.dotted").font(.caption).foregroundStyle(isSelected ? Palette.card : Palette.label)
        case .planned(_, let symbol): dashed(symbol, isSelected ? Palette.card : ScoreKind.strain.ink)
        case .plannedRest: dashed("zzz", isSelected ? Palette.card : Palette.label)
        case .ticked(_, let symbol):
            Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(isSelected ? Palette.card : ScoreKind.strain.ink)
        case .unknown: Circle().fill(isSelected ? Palette.card : Palette.track).frame(width: 4, height: 4)
        }
    }

    /// Dashed means planned, not done.
    private func dashed(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: ring * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: ring, height: ring)
            .overlay { Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5])) }
    }

    private func badge(_ count: Int) -> some View {
        Text(verbatim: "\(count)")
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(isSelected ? Palette.text : Palette.card)
            .frame(minWidth: 15, minHeight: 15)
            .background(isSelected ? Palette.card : Palette.text, in: .circle)
            .offset(x: 9, y: -7)
    }

    private var spoken: String {
        let date = "\(HeraFormat.weekday(day.weekday)), \(HeraFormat.day(day))" + (isToday ? ", " + tr("today", "heute") : "")
        switch activity {
        case .workouts(let kind, let count):
            return date + ", " + (count == 1 ? kind.title : tr("\(count) workouts, first \(kind.title)", "\(count) Trainings, zuerst \(kind.title)"))
        case .rest: return date + ", " + tr("rest day", "Ruhetag")
        case .open: return date + ", " + tr("no workout yet", "noch kein Training")
        case .planned(let title, _): return date + ", " + tr("planned: \(title)", "geplant: \(title)")
        case .plannedRest: return date + ", " + tr("rest day planned", "Ruhetag geplant")
        case .ticked(let title, _): return date + ", " + tr("done: \(title)", "erledigt: \(title)")
        case .unknown: return date + ", " + (isAhead ? tr("no workout planned", "kein Training geplant") : tr("nothing recorded", "nichts aufgezeichnet"))
        }
    }
}
