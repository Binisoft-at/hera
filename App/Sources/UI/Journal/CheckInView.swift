import SwiftUI
import BinisoftKit
import HeraCore

/// The morning check-in: three calm questions one after another, then the day's Recovery appears.
struct CheckInView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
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
            .padding(.horizontal, Space.page)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background.ignoresSafeArea())
        // A bar, not an inset: what scrolls behind it fades out instead of running through the buttons.
        .safeAreaBar(edge: .bottom, spacing: 0) { if Self.items.indices.contains(position) { controls } else { doneButton } }
        .navigationTitle(title)
        .inlineNavigationTitle()
    }

    private var title: String {
        day == DayKey(Date()) ? tr("Check-in", "Check-in") : HeraFormat.day(day)
    }

    private var progress: some View {
        HStack(spacing: Space.small) {
            ForEach(Self.items.indices, id: \.self) { index in
                Capsule()
                    .fill(index <= position ? Palette.text : Palette.track)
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
        .padding(.horizontal, Space.page)
        .padding(.bottom, Space.small)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var doneButton: some View {
        Button { dismiss() } label: {
            Text(tr("Done", "Fertig")).font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.heraMain).controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.medium)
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
            .background(isSelected ? tint : Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// While the new number is being calculated Hera thinks. Then the number stands first, and she says what happened to the answers.
private struct CheckInResult: View {
    let day: DayKey

    @Environment(AppModel.self) private var app
    @Environment(\.buddyPresence) private var presence
    @State private var isWaiting = false
    @State private var isReady = false

    /// Somebody who skipped every question has saved nothing.
    private var hasAnswers: Bool { app.store.notes[day]?.checkIn.mean != nil }

    var body: some View {
        VStack(spacing: Space.large) {
            if isReady { result } else { calculating.opacity(isWaiting ? 1 : 0) }
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: isReady) { _, new in new && hasAnswers }
        .task { await wait() }
    }

    /// The answers have just been saved. The new number takes a moment, on an older iPhone a few seconds.
    private func wait() async {
        guard hasAnswers, app.health.isCalculating else { isReady = true; return }
        isWaiting = true
        // Not shorter, or she would only flash up.
        try? await Task.sleep(for: .milliseconds(500))
        for _ in 0..<60 where app.health.isCalculating {
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { isReady = true }
    }

    private var calculating: some View {
        VStack(spacing: Space.large) {
            if presence.showsFigure { BuddyFigure(mood: .thinking, size: 96) } else { ProgressView().frame(height: 96) }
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
            ScoreRing(score: card.result, size: 176, lineWidth: 16).padding(.top, Space.small)
            VStack(spacing: Space.small) {
                Text(card.word.isEmpty ? card.kind.title : card.word)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.text)
                Text(card.summary)
                    .font(.body)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = card.stateText { ShortText(note, spoken: card.spokenNote).font(.footnote).foregroundStyle(Palette.label) }
            }
            .multilineTextAlignment(.center)
            if let part = share(of: card) { Pill(text: part, symbol: "hand.tap", tint: Palette.info) }
            Button(tr("What it is made of", "Woraus sie besteht")) { app.open(.metric(.recovery)) }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44)
            // No celebration here: next to the number it would look like praise for it.
            HeraCard { BuddyCard(mood: hasAnswers ? .explaining : .idle, title: title, text: hasAnswers ? saved : skipped) }
        } else {
            Group {
                if presence.showsFigure {
                    BuddyFigure(mood: hasAnswers ? .celebrating : .idle, size: 96)
                } else {
                    Image(systemName: hasAnswers ? "checkmark.circle" : "sun.horizon")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(hasAnswers ? Palette.better : Palette.label)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, Space.large)
            VStack(spacing: Space.small) {
                Text(title).font(.title2.weight(.bold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Text(hasAnswers ? reason : skipped).font(.body).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            if lacksNight { nightRow }
        }
    }

    /// Nobody measured the night. Two times are enough for Recovery, and this is the moment when they are still known.
    private var lacksNight: Bool {
        guard !app.health.isMirror, app.store.person.sleepNotes[day.text] == nil else { return false }
        let record = app.health.record(day)
        return record?.night == nil && record?.isNightRunning != true
    }

    private var nightRow: some View {
        Button { app.open(.sleepNote(day)) } label: {
            HeraCard {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "bed.double.fill", tint: ScoreKind.sleep.ink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Enter the night", "Nacht eintragen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Text(tr("I have no sleep for this night. Tell me when you slept.", "Von dieser Nacht habe ich keinen Schlaf. Sag mir, wann du geschlafen hast."))
                            .font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    // MARK: Words

    private var title: String { hasAnswers ? tr("Your answers are saved", "Deine Antworten sind gesichert") : tr("Nothing entered", "Nichts eingetragen") }
    private var saved: String { tr("They also count for your patterns in the journal.", "Sie zählen auch für deine Muster im Journal.") }
    private var skipped: String { tr("That's fine. You can answer the questions in the journal at any time.", "Das ist in Ordnung. Du kannst die Fragen jederzeit im Journal beantworten.") }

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
