import SwiftUI
import HeraCore

/// A month at a time, with a small mark for how recovered you were. Tap a day to see it on every page.
struct DayPickerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MonthPager(months: months, start: app.day.monthStart) { day in
            app.day = day
            dismiss()
        }
        .navigationTitle(tr("Choose a day", "Tag wählen"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Today", "Heute")) {
                    app.day = DayKey(Date())
                    dismiss()
                }
            }
        }
    }

    /// From the first day with data to this month, but at least three months.
    private var months: [MonthGrid] {
        let today = DayKey(Date()), first = app.health.span?.lowerBound ?? today
        // Old, single entries in Apple Health shouldn't make a list of decades.
        let start = max(min(first, app.day, today - 80), today - 366 * 12)
        return MonthGrid.range(min(start, app.day), today)
    }
}

private struct MonthPager: View {
    let months: [MonthGrid]
    let choose: (DayKey) -> Void

    @Environment(AppModel.self) private var app
    @State private var shown: DayKey?

    init(months: [MonthGrid], start: DayKey, choose: @escaping (DayKey) -> Void) {
        self.months = months
        self.choose = choose
        _shown = State(initialValue: start)
    }

    private var index: Int { months.firstIndex { $0.month == shown } ?? months.count - 1 }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.small) {
                header
                weekdays
                pager
                legend
            }
            .padding(.bottom, Space.section)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: shown)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(months.indices.contains(index) ? months[index].title : "")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.text)
                .contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.small)
            arrow("chevron.left", tr("Previous month", "Voriger Monat"), by: -1)
            arrow("chevron.right", tr("Next month", "Nächster Monat"), by: 1)
        }
        .padding(.horizontal, Space.large)
        .animation(.snappy, value: shown)
    }

    private func arrow(_ symbol: String, _ title: String, by step: Int) -> some View {
        let target = index + step
        let isPossible = months.indices.contains(target)
        return Button {
            guard isPossible else { return }
            withAnimation(.snappy) { shown = months[target].month }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(isPossible ? Palette.accent : Palette.track)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isPossible)
        .accessibilityLabel(title)
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(1...7, id: \.self) { weekday in
                Text(HeraFormat.shortWeekday(weekday)).font(.caption.weight(.medium)).foregroundStyle(Palette.label).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Space.medium)
        .accessibilityHidden(true)
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(months, id: \.month) { month in
                    MonthPage(grid: month, choose: choose)
                        .padding(.horizontal, Space.medium)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .scrollIndicators(.never)
        // Room for six weeks, so the page doesn't jump from month to month.
        .frame(height: MonthPage.rowHeight * 6)
    }

    private var legend: some View {
        HStack(spacing: Space.medium) {
            Text(ScoreKind.recovery.title).foregroundStyle(Palette.label)
            ForEach([LevelBand.high, .medium, .low], id: \.self) { band in
                HStack(spacing: 4) {
                    RecoveryDot(band: band)
                    Text(band.title).foregroundStyle(Palette.body)
                }
            }
        }
        .font(.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, Space.large)
        .padding(.top, 4)
        .accessibilityHidden(true)
    }
}

private struct MonthPage: View {
    let grid: MonthGrid
    let choose: (DayKey) -> Void

    static let rowHeight: CGFloat = 44

    @Environment(AppModel.self) private var app

    var body: some View {
        let today = DayKey(Date())
        VStack(spacing: 0) {
            ForEach(0..<(grid.days.count / 7), id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in cell(grid.days[week * 7 + column], today: today) }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ day: DayKey?, today: DayKey) -> some View {
        if let day {
            DayCell(day: day, recovery: app.health[.recovery][day], isSelected: day == app.day, isToday: day == today, isAhead: day > today) { choose(day) }
                .frame(maxWidth: .infinity)
                .frame(height: Self.rowHeight)
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: Self.rowHeight)
        }
    }
}

private struct DayCell: View {
    let day: DayKey
    let recovery: Double?
    let isSelected: Bool
    let isToday: Bool
    let isAhead: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(verbatim: "\(day.dayOfMonth)")
                    .font(.body.weight(isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .frame(width: 32, height: 30)
                    .background {
                        if isSelected { Circle().fill(Palette.text) } else if isToday { Circle().strokeBorder(Palette.accent, lineWidth: 1.5) }
                    }
                if let recovery { RecoveryDot(band: LevelBand(recovery)) } else { Color.clear.frame(width: 8, height: 8) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAhead)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var ink: Color {
        if isSelected { return Palette.card }
        if isAhead { return Palette.label.opacity(0.5) }
        return isToday ? Palette.accent : Palette.text
    }

    private var spoken: String {
        let date = HeraFormat.weekday(day.weekday) + ", " + HeraFormat.day(day, withYear: true)
        guard let recovery else { return date }
        return date + ", \(ScoreKind.recovery.title) " + MetricID.recovery.text(recovery)
    }
}

/// Full, half or empty: readable without telling the colours apart.
private struct RecoveryDot: View {
    let band: LevelBand

    var body: some View {
        Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(color).frame(width: 8, height: 8)
    }

    private var symbol: String {
        switch band {
        case .high: "circle.fill"
        case .medium: "circle.lefthalf.filled"
        case .low: "circle"
        }
    }

    private var color: Color {
        switch band {
        case .high: ScoreKind.recovery.ink
        case .medium: ScoreKind.energy.ink
        case .low: ScoreKind.strain.ink
        }
    }
}
