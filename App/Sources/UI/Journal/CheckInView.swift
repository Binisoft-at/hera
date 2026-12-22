import SwiftUI
import BinisoftKit
import HeraCore

/// The morning check-in: three calm questions one after another, then the day's Recovery appears.
struct CheckInView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Index of the question. Behind the last one comes the result.
    @State private var position = 0
    @State private var isForward = true
    @State private var isMoving = false

    private static let items = CheckIn.Item.allCases

    private var day: DayKey { app.day }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.large) {
                progress
                ZStack(alignment: .top) {
                    if Self.items.indices.contains(position) {
                        CheckInQuestion(item: Self.items[position], day: day) { step in choose(step) }
                            .id(position)
                            .transition(slide)
                    } else {
                        CheckInResult(day: day).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { if Self.items.indices.contains(position) { controls } }
        .navigationTitle(title)
        .inlineNavigationTitle()
    }

    private var title: String {
        day == DayKey(Date()) ? tr("Check-in", "Check-in") : HeraFormat.day(day)
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(Self.items.indices, id: \.self) { index in
                Capsule()
                    .fill(index <= position ? Palette.accent : Palette.track)
                    .frame(width: index == position ? 26 : 10, height: 6)
            }
        }
        .frame(height: 20)
        .opacity(position < Self.items.count ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Question \(min(position + 1, Self.items.count)) of \(Self.items.count)", "Frage \(min(position + 1, Self.items.count)) von \(Self.items.count)"))
        .accessibilityHidden(position >= Self.items.count)
    }

    private var controls: some View {
        HStack {
            Button { move(to: position - 1) } label: {
                Label(tr("Back", "Zurück"), systemImage: "chevron.left").frame(minWidth: 44, minHeight: 48).contentShape(.rect)
            }
            .opacity(position > 0 ? 1 : 0)
            .disabled(position == 0)
            .accessibilityHidden(position == 0)
            Spacer()
            Button { move(to: position + 1) } label: {
                Text(isAnswered ? tr("Next", "Weiter") : tr("Skip", "Überspringen")).frame(minWidth: 44, minHeight: 48).contentShape(.rect)
            }
            .foregroundStyle(isAnswered ? Palette.accent : Palette.label)
        }
        .font(.body.weight(.medium))
        .buttonStyle(.plain)
        .foregroundStyle(Palette.label)
        .padding(.horizontal, Space.section)
        .padding(.bottom, Space.small)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    /// Answered before. The word stays for the moment between a tap and the next question.
    private var isAnswered: Bool {
        !isMoving && Self.items.indices.contains(position) && app.store.notes[day]?.checkIn[Self.items[position]] != nil
    }

    // MARK: Moving

    private func choose(_ step: Int) {
        guard !isMoving, Self.items.indices.contains(position) else { return }
        let item = Self.items[position], next = position + 1
        withAnimation(.snappy) { app.store.setCheckIn(item, step, on: day) }
        isMoving = true
        // Long enough to see what was chosen.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            isMoving = false
            move(to: next)
        }
    }

    private func move(to next: Int) {
        guard !isMoving, next != position, next >= 0 else { return }
        isForward = next > position
        // The question that leaves must know the direction before it goes.
        Task { @MainActor in withAnimation(.snappy(duration: 0.35)) { position = next } }
    }

    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity))
    }
}

/// One question with five big, soft buttons.
private struct CheckInQuestion: View {
    let item: CheckIn.Item
    let day: DayKey
    let choose: (Int) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var chosen: Int? { app.store.notes[day]?.checkIn[item] }

    var body: some View {
        VStack(spacing: Space.section) {
            Text(item.question)
                .font(.title.weight(.semibold))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if typeSize.isAccessibilitySize { list } else { row }
        }
        .padding(.top, Space.large)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private var row: some View {
        VStack(spacing: Space.medium) {
            HStack(spacing: Space.small) {
                ForEach(Array(CheckIn.scale), id: \.self) { step in
                    Button { choose(step) } label: {
                        CheckInSymbol(item: item, step: step, size: 32)
                            .frame(maxWidth: .infinity, minHeight: 92)
                            .modifier(CheckInButtonLook(tint: item.tint, isSelected: chosen == step))
                    }
                    .pressable()
                    .accessibilityLabel(label(step))
                    .accessibilityAddTraits(chosen == step ? .isSelected : [])
                }
            }
            HStack {
                Text(item.ends.low)
                Spacer()
                Text(item.ends.high)
            }
            .font(.subheadline)
            .foregroundStyle(Palette.label)
            .padding(.horizontal, 4)
            .accessibilityHidden(true)
        }
    }

    /// With very large text every step gets its own line and its word.
    private var list: some View {
        VStack(spacing: Space.small) {
            ForEach(Array(CheckIn.scale.reversed()), id: \.self) { step in
                Button { choose(step) } label: {
                    HStack(spacing: Space.medium) {
                        CheckInSymbol(item: item, step: step, size: 32)
                        Text(item.word(step)).font(.title3.weight(.medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.large)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .modifier(CheckInButtonLook(tint: item.tint, isSelected: chosen == step))
                }
                .pressable()
                .accessibilityLabel(label(step))
                .accessibilityAddTraits(chosen == step ? .isSelected : [])
            }
        }
    }

    private func label(_ step: Int) -> String { tr("\(step) of 5, \(item.word(step))", "\(step) von 5, \(item.word(step))") }
}

private struct CheckInButtonLook: ViewModifier {
    let tint: Color
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isSelected ? Palette.card : tint)
            .background(isSelected ? tint : Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// Hera thinks for a moment, then the Recovery number appears.
private struct CheckInResult: View {
    let day: DayKey

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isReady = false

    var body: some View {
        VStack(spacing: Space.large) {
            if isReady { result } else { thinking }
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: isReady)
        .task { await wait() }
    }

    /// The answers have just been saved. The new number takes a moment, on an older iPhone a few seconds.
    private func wait() async {
        try? await Task.sleep(for: .milliseconds(900))
        for _ in 0..<60 where app.health.isCalculating {
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { isReady = true }
    }

    private var thinking: some View {
        VStack(spacing: Space.large) {
            BuddyFigure(mood: .thinking, size: 104)
            Text(tr("One moment, Hera is adding it up", "Einen Moment, Hera zählt zusammen"))
                .font(.headline)
                .foregroundStyle(Palette.label)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, Space.section)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var result: some View {
        if let record = app.health.record(day), record.recovery.score.state.hasNumber {
            let card = record.card(.recovery)
            ZStack {
                if !reduceMotion { HeartBurst() }
                ScoreRing(score: card.result, size: 176, lineWidth: 16)
            }
            .padding(.top, Space.small)
            VStack(spacing: 6) {
                Text(card.word.isEmpty ? card.kind.title : card.word)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.text)
                Text(card.summary)
                    .font(.body)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = card.stateText { Text(note).font(.footnote).foregroundStyle(Palette.label) }
            }
            .multilineTextAlignment(.center)
            if let part = share(of: card) { Pill(text: part, symbol: "hand.tap", tint: Palette.info) }
            buttons(hasNumber: true)
        } else {
            BuddyFigure(mood: .celebrating, size: 112).padding(.top, Space.small)
            VStack(spacing: 6) {
                Text(tr("Thanks, that is noted", "Danke, ist notiert")).font(.title2.weight(.bold)).foregroundStyle(Palette.text)
                Text(reason).font(.body).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            buttons(hasNumber: false)
        }
    }

    private func buttons(hasNumber: Bool) -> some View {
        VStack(spacing: 4) {
            Button { dismiss() } label: {
                Text(tr("Done", "Fertig")).font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Palette.accent)
            if hasNumber {
                Button(tr("What it is made of", "Woraus sie besteht")) { app.open(.metric(.recovery)) }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
            }
        }
        .padding(.top, Space.small)
    }

    /// "Your check-in: +2 points". Nothing when it changed less than a point.
    private func share(of card: ScoreCard) -> String? {
        guard let points = card.rows.first(where: { $0.id == RecoveryDriver.checkIn.rawValue && $0.isAvailable })?.points, points != 0 else { return nil }
        let text = HeraFormat.signed(Double(points))
        return abs(points) == 1 ? tr("Your check-in: \(text) point", "Dein Check-in: \(text) Punkt") : tr("Your check-in: \(text) points", "Dein Check-in: \(text) Punkte")
    }

    private var reason: String {
        if app.health.isMirror {
            return tr("Your iPhone includes it in your Recovery with the next sync.", "Dein iPhone rechnet das beim nächsten Abgleich in deine Erholung ein.")
        }
        if case .tooEarly(let have, let need)? = app.health.record(day)?.recovery.score.state {
            return tr("Your Recovery appears after \(need) nights. You have \(have) so far.", "Deine Erholung erscheint nach \(need) Nächten. Bisher sind es \(have).")
        }
        return tr("There is no Recovery for this day, but your answers count for your patterns.",
                  "Für diesen Tag gibt es keine Erholung, aber deine Antworten zählen für deine Muster.")
    }
}

/// A few hearts fly out once.
private struct HeartBurst: View {
    @State private var isOut = false

    private static let count = 12

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { index in heart(index) }
        }
        .onAppear { withAnimation(.easeOut(duration: 1.3)) { isOut = true } }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func heart(_ index: Int) -> some View {
        let angle = Double(index) / Double(Self.count) * 2 * Double.pi
        let distance: Double = isOut ? (index.isMultiple(of: 2) ? 150 : 122) : 60
        let colors = ScoreKind.recovery.gradient
        return HeartShape()
            .fill(index.isMultiple(of: 3) ? Palette.accent : colors[index % colors.count])
            .frame(width: index.isMultiple(of: 2) ? 15 : 10, height: index.isMultiple(of: 2) ? 14 : 9)
            .scaleEffect(isOut ? 1 : 0.3)
            .opacity(isOut ? 0 : 1)
            .offset(x: CGFloat(cos(angle) * distance), y: CGFloat(sin(angle) * distance))
    }
}
