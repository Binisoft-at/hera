import SwiftUI
import BinisoftKit
import HeraCore

/// Month, arrows and the seven days of the week, each with a ring that fills with the answers. Swiping changes the week.
struct JournalWeekStrip: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isForward = true

    private var today: DayKey { DayKey(Date()) }
    private var week: DayKey { app.day.weekStart }

    var body: some View {
        VStack(spacing: Space.small) {
            header
            // Both weeks are there while they change, so they lie on top of each other.
            ZStack { days.id(week).transition(slide) }
        }
        .padding(.horizontal, Space.page)
        .frame(maxWidth: 760)
        .padding(.bottom, Space.small)
        .frame(maxWidth: .infinity)
        .clipped()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Palette.background, ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(.rect)
        .highPriorityGesture(swipe)
        .sensoryFeedback(.selection, trigger: app.day)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(HeraFormat.month(app.day.month)) \(app.day.year)")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.text)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.small)
            if !app.isToday {
                Button(tr("Today", "Heute")) { show(today) }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            arrow("chevron.left", tr("Previous week", "Vorherige Woche"), by: -7)
            arrow("chevron.right", tr("Next week", "Nächste Woche"), by: 7)
                .disabled(week == today.weekStart)
        }
        .frame(minHeight: 44)
    }

    private func arrow(_ symbol: String, _ title: String, by days: Int) -> some View {
        Button { show(app.day + days) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.body)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Days

    private var days: some View {
        let asked = app.store.activeFactors, automatic: [JournalFactor] = []
        // "Today" is smaller in large text. The numbers and rings still share a line.
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(DayKey.range(week, week + 6), id: \.self) { day in
                cell(day, progress: JournalDay(day, asked: asked, automatic: automatic, book: app.store.journal,
                                               readings: app.health.record(day)?.journal ?? []).progress)
            }
        }
    }

    private func cell(_ day: DayKey, progress: JournalDayProgress) -> some View {
        let isSelected = day == app.day, isAhead = day > today
        return Button { show(day) } label: {
            VStack(spacing: 5) {
                Text(day == today ? tr("Today", "Heute") : HeraFormat.shortWeekday(day.weekday))
                    .font(.caption2.weight(day == today ? .semibold : .regular))
                    .foregroundStyle(day == today ? Palette.text : Palette.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // With large text the word would touch both edges of the field.
                    .padding(.horizontal, 4)
                Text(verbatim: "\(day.dayOfMonth)")
                    .font(.subheadline.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                JournalProgressRing(progress: progress)
            }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Palette.raised : .clear, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The system fades it to half by itself. Faded twice, nobody could read the dates.
        .disabled(isAhead)
        .accessibilityLabel(HeraFormat.weekday(day.weekday) + ", " + HeraFormat.day(day))
        .accessibilityValue(isAhead ? "" : progress.spokenText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Moving

    /// Days ahead have nothing to answer, so the newest one is today.
    private func show(_ day: DayKey) {
        let next = min(day, today)
        guard next != app.day else { return }
        guard next.weekStart != week else { withAnimation(.snappy) { app.day = next }; return }
        isForward = next > app.day
        // The week that leaves must know the direction before it goes.
        Task { @MainActor in withAnimation(.snappy) { app.day = next } }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let across = value.translation.width, down = value.translation.height
                guard abs(across) > 40, abs(across) > abs(down) * 1.4 else { return }
                show(app.day + (across < 0 ? 7 : -7))
            }
    }

    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity))
    }
}

/// Fills with the answered questions and becomes a check mark when the day is complete.
struct JournalProgressRing: View {
    let progress: JournalDayProgress
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            if progress.isComplete {
                Circle().fill(Palette.better)
                Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(Palette.card)
            } else {
                Circle().inset(by: 1.5).stroke(Palette.track, lineWidth: 3)
                Circle().inset(by: 1.5).trim(from: 0, to: progress.share)
                    .stroke(Palette.better, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }
}
