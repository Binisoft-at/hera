import SwiftUI
import HeraCore

/// Repetitions: a big number that begins with the plan and is right after one or two taps.
struct SessionCounter: View {
    let model: SessionModel

    var body: some View {
        VStack(spacing: Space.medium) {
            counter
            hints
        }
    }

    /// One element for VoiceOver, changed by swiping up and down. The hints below are read on their own.
    private var counter: some View {
        VStack(spacing: Space.medium) {
            HStack(spacing: Space.large) {
                SessionRoundButton(title: tr("One less", "Eine weniger"), symbol: "minus") { model.addCount(-1) }
                    .disabled(model.count == 0)
                    .buttonRepeatBehavior(.enabled)
                Text(verbatim: "\(model.count)")
                    .font(.system(size: 92, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(model.count)))
                    .animation(.snappy, value: model.count)
                    .frame(minWidth: 130)
                SessionRoundButton(title: tr("One more", "Eine mehr"), symbol: "plus") { model.addCount(1) }
                    .buttonRepeatBehavior(.enabled)
            }
            Text(tr("Repetitions", "Wiederholungen")).font(.headline).foregroundStyle(Palette.body)
        }
        .sensoryFeedback(.selection, trigger: model.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Repetitions", "Wiederholungen"))
        .accessibilityValue("\(model.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.addCount(1)
            case .decrement: model.addCount(-1)
            @unknown default: break
            }
        }
    }

    private var hints: some View {
        HStack(spacing: Space.small) {
            if let planned = model.step?.step.count { Pill(text: tr("Plan \(planned)", "Plan \(planned)"), symbol: "target", tint: Palette.body) }
            if let last = model.lastAnswer { Pill(text: last, symbol: "clock.arrow.circlepath", tint: Palette.body).accessibilityElement(children: .ignore).accessibilityLabel(tr("Last time \(last)", "Letztes Mal \(last)")) }
            if let intensity = model.step?.step.intensity { Pill(text: intensity.title, symbol: intensity.isHard ? "flame.fill" : "heart.fill", tint: Palette.body) }
        }
    }
}

/// A value for a metric: typed, or changed step by step from the last one.
struct SessionMeasure: View {
    let model: SessionModel
    let metric: MetricID
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var last: Double? { model.lastValue(metric) }
    private var isUnreadable: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty && SessionDisplay.value(text, for: metric) == nil }

    var body: some View {
        VStack(spacing: Space.medium) {
            SymbolBadge(symbol: metric.symbol, tint: metric.tint, size: 48)
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(Palette.axis))
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .frame(maxWidth: 220)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(metric.title)
                    #if os(iOS)
                    .keyboardType(isClock ? .numbersAndPunctuation : .decimalPad)
                    #endif
                Text(SessionDisplay.unit(for: metric)).font(.title2).foregroundStyle(Palette.label)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            HStack(spacing: Space.section) {
                SessionRoundButton(title: tr("Less", "Weniger"), symbol: "minus") { change(-1) }.buttonRepeatBehavior(.enabled)
                SessionRoundButton(title: tr("More", "Mehr"), symbol: "plus") { change(1) }.buttonRepeatBehavior(.enabled)
            }
            .disabled(SessionDisplay.value(text, for: metric) == nil && last == nil)
            if isUnreadable {
                Label(tr("Hera can't read this number.", "Diese Zahl kann Hera nicht lesen."), systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Palette.worse)
            } else if let last {
                Button(tr("Last time \(metric.text(last))", "Zuletzt \(metric.text(last))")) { text = SessionDisplay.typed(last, for: metric) }
                    .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: Space.smallCorner)).tint(Palette.body)
            }
        }
        .onAppear { if let value = model.value { text = SessionDisplay.typed(value, for: metric) } }
        .onChange(of: text) { _, new in model.give(value: SessionDisplay.value(new, for: metric)) }
        #if os(iOS)
        // A number pad has no Return key.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done", "Fertig")) { isFocused = false }
            }
        }
        #endif
    }

    private var isClock: Bool { if case .clock = metric.info.format { true } else { false } }
    private var placeholder: String { isClock ? "00:00" : "0" }

    private func change(_ direction: Double) {
        guard let value = SessionDisplay.value(text, for: metric) ?? last else { return }
        // The first tap only takes over the last value.
        let isNew = text.trimmingCharacters(in: .whitespaces).isEmpty
        text = SessionDisplay.typed(isNew ? value : value + direction * SessionDisplay.change(for: metric), for: metric)
    }
}

/// A question with choices, or with room for own words.
struct SessionQuestion: View {
    let model: SessionModel
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var options: [String] { model.step?.step.options ?? [] }
    /// "1" to "10" fit next to each other.
    private var isScale: Bool { options.count > 2 && options.allSatisfy { $0.count <= 3 } }

    var body: some View {
        VStack(spacing: Space.medium) {
            Image(systemName: "questionmark.bubble").font(.system(size: 40, weight: .light)).foregroundStyle(model.item.sessionScore.ink).accessibilityHidden(true)
            if options.isEmpty {
                field
            } else if isScale {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: Space.small)], spacing: Space.small) {
                    ForEach(options, id: \.self) { option in choice(option) }
                }
            } else {
                VStack(spacing: Space.small) { ForEach(options, id: \.self) { option in choice(option) } }
            }
        }
        .sensoryFeedback(.selection, trigger: model.answer)
    }

    private var field: some View {
        TextField(tr("Your answer", "Deine Antwort"), text: $text, prompt: Text(tr("Your answer", "Deine Antwort")).foregroundStyle(Palette.axis), axis: .vertical)
            .lineLimit(3...8)
            .textFieldStyle(.plain)
            .foregroundStyle(Palette.text)
            .focused($isFocused)
            .padding(Space.large)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .onAppear { text = model.answer ?? "" }
            .onChange(of: text) { _, new in model.give(answer: new.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private func choice(_ option: String) -> some View {
        let isChosen = model.answer == option, tint = model.item.sessionScore
        return Button {
            withAnimation(.snappy) { model.give(answer: isChosen ? "" : option) }
        } label: {
            HStack(spacing: Space.small) {
                Text(option).font(.body.weight(isChosen ? .semibold : .regular)).multilineTextAlignment(.leading)
                if !isScale {
                    Spacer(minLength: Space.small)
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? tint.ink : Palette.axis)
                }
            }
            .foregroundStyle(Palette.text)
            .padding(.horizontal, isScale ? 4 : Space.large)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isChosen ? AnyShapeStyle(tint.gradient[0].opacity(0.2)) : AnyShapeStyle(Palette.card), in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .overlay {
                if isChosen { RoundedRectangle(cornerRadius: Space.smallCorner, style: .continuous).strokeBorder(tint.ink, lineWidth: 1.5) }
            }
        }
        .pressable()
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
