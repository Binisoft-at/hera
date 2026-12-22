import SwiftUI
import HeraCore

extension JournalFactor {
    /// Four or five numbers to tap don't fit next to the question: each of them would be too small.
    var needsOwnLine: Bool { if case .scale(let low, let high) = answer { (3...4).contains(abs(high - low)) } else { false } }
}

/// The control that fits a question: yes and no, an amount, a scale or a time.
struct JournalAnswerControl: View {
    let row: JournalRow
    let answer: (JournalValue?) -> Void

    var body: some View {
        switch row.factor.answer {
        case .yesNo: JournalYesNoControl(row: row, answer: answer)
        case .amount: JournalAmountControl(row: row, answer: answer)
        case .scale(let low, let high): JournalScaleControl(row: row, low: min(low, high), high: max(low, high), answer: answer)
        case .time: JournalTimeControl(row: row, answer: answer)
        }
    }
}

/// ✕ / – / ✓. The dash in the middle means "not answered", never "no".
struct JournalYesNoControl: View {
    let row: JournalRow
    let answer: (JournalValue?) -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment("xmark", tr("No", "Nein"), .no)
            segment("minus", tr("No answer", "Keine Antwort"), nil)
            segment("checkmark", tr("Yes", "Ja"), .yes)
        }
        .padding(.horizontal, 3)
        .background(Capsule().fill(Palette.raised).frame(height: 38))
        .sensoryFeedback(.selection, trigger: row.value)
        .animation(.snappy(duration: 0.2), value: row.value)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.factor.title.text)
        .accessibilityValue(row.factor.text(row.value))
    }

    private func segment(_ symbol: String, _ title: String, _ value: JournalValue?) -> some View {
        let isSelected = row.value == value
        return Button { answer(value) } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(ink(value, isSelected))
                .frame(width: 44, height: 32)
                .background { if isSelected { mark(value) } }
                .frame(height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func ink(_ value: JournalValue?, _ isSelected: Bool) -> Color {
        guard isSelected, value != nil else { return Palette.label }
        return row.isCopied ? Palette.text : Palette.card
    }

    /// A copied answer is only outlined until the person has confirmed it.
    @ViewBuilder private func mark(_ value: JournalValue?) -> some View {
        if value == nil {
            // The fill alone is hard to see in the dark.
            Capsule().fill(Palette.card).strokeBorder(Palette.label.opacity(0.45), lineWidth: 1)
        } else if row.isCopied {
            Capsule().strokeBorder(Palette.text.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        } else {
            Capsule().fill(Palette.text)
        }
    }
}

/// − value +. Tap the value to type it exactly, to say "none", or to take the answer back.
struct JournalAmountControl: View {
    let row: JournalRow
    let answer: (JournalValue?) -> Void

    @State private var isTyping = false
    @State private var typed = ""

    var body: some View {
        JournalDraft(row: row, answer: answer) { value, change in
            HStack(spacing: 0) {
                step("minus", tr("Less", "Weniger"), isOff: number(value) == 0) { change(row.factor.stepped(value, up: false)) }
                menu(value, change)
                step("plus", tr("More", "Mehr"), isOff: false) { change(row.factor.stepped(value, up: true)) }
            }
            .background(Capsule().fill(Palette.raised).frame(height: 38))
            .alert(row.factor.title.text, isPresented: $isTyping) {
                exactField
                Button(tr("Save", "Sichern")) { if let exact = row.factor.amount(from: typed) { change(exact) } }
                Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
            } message: {
                Text(unitHint)
            }
        }
    }

    private func number(_ value: JournalValue?) -> Double? { value.flatMap { row.factor.number($0) } }

    private var unitHint: String {
        guard case .amount(let unit, _, _, _, _) = row.factor.answer else { return "" }
        let word = unit.plural.text
        return word.isEmpty ? tr("Type a number.", "Gib eine Zahl ein.") : tr("Type the amount in \(word).", "Gib die Menge ein (\(word)).")
    }

    private var exactField: some View {
        TextField(tr("Amount", "Menge"), text: $typed)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
    }

    private func step(_ symbol: String, _ title: String, isOff: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(isOff ? Palette.label.opacity(0.4) : Palette.body)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(isOff)
        .accessibilityLabel(row.factor.title.text + ", " + title)
    }

    private func menu(_ value: JournalValue?, _ change: @escaping (JournalValue?) -> Void) -> some View {
        Menu {
            Button(tr("Type exactly…", "Genau eingeben…"), systemImage: "keyboard") {
                typed = number(value).map { HeraFormat.number($0, decimals: $0 == $0.rounded() ? 0 : 1) } ?? ""
                isTyping = true
            }
            Button(tr("None", "Keines"), systemImage: "0.circle") { change(.amount(0)) }
            if row.own != nil {
                Button(tr("Remove answer", "Antwort entfernen"), systemImage: "arrow.uturn.backward", role: .destructive) { change(nil) }
            }
        } label: {
            Text(value == nil ? "–" : row.factor.text(value))
                .font(.subheadline.weight(value == nil ? .regular : .semibold))
                .foregroundStyle(value == nil ? Palette.label : Palette.text)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(minWidth: 58, maxWidth: 108, minHeight: 44)
                .contentShape(.rect)
                .animation(.snappy(duration: 0.2), value: value)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(row.factor.title.text)
        .accessibilityValue(row.factor.text(value))
        .accessibilityHint(tr("Opens exact input", "Öffnet die genaue Eingabe"))
    }
}

/// Small numbered circles. Tap the chosen one again to take the answer back.
struct JournalScaleControl: View {
    let row: JournalRow
    let low: Int
    let high: Int
    let answer: (JournalValue?) -> Void

    private var chosen: Int? { if case .scale(let step)? = row.value { step } else { nil } }

    var body: some View {
        Group {
            if high - low < 5 { circles } else { list }
        }
        .sensoryFeedback(.selection, trigger: row.value)
        .animation(.snappy(duration: 0.2), value: row.value)
    }

    private var circles: some View {
        HStack(spacing: 0) {
            ForEach(Array(low...high), id: \.self) { step in circle(step) }
        }
    }

    private func circle(_ step: Int) -> some View {
        let isSelected = chosen == step
        return Button { answer(isSelected ? nil : .scale(step)) } label: {
            Text(verbatim: "\(step)")
                .font(.footnote.weight(isSelected ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Palette.card : Palette.body)
                .frame(width: 36, height: 36)
                .background(isSelected ? Palette.text : Palette.raised, in: .circle)
                .frame(minWidth: 44, maxWidth: 56, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.factor.title.text + ", " + row.factor.text(.scale(step)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Longer scales come from imported programs and don't fit into one row.
    private var list: some View {
        Menu {
            ForEach(Array(low...high), id: \.self) { step in
                Button { answer(.scale(step)) } label: { Text(verbatim: "\(step)") }
            }
            if row.own != nil { Button(tr("Remove answer", "Antwort entfernen"), role: .destructive) { answer(nil) } }
        } label: {
            Text(row.factor.text(row.value))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(row.value == nil ? Palette.label : Palette.text)
                .monospacedDigit()
                .padding(.horizontal, 14)
                .frame(minWidth: 72, minHeight: 38)
                .background(Palette.raised, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(row.factor.title.text)
        .accessibilityValue(row.factor.text(row.value))
    }
}

/// A clock time, "none", or no answer.
struct JournalTimeControl: View {
    let row: JournalRow
    let answer: (JournalValue?) -> Void

    var body: some View {
        JournalDraft(row: row, answer: answer) { value, change in
            HStack(spacing: 4) {
                if case .time(let time)? = value {
                    picker(time, change)
                } else {
                    Text(value == nil ? "–" : row.factor.text(value))
                        .font(.subheadline.weight(value == nil ? .regular : .semibold))
                        .foregroundStyle(value == nil ? Palette.label : Palette.text)
                }
                menu(value, change)
            }
        }
    }

    private func picker(_ time: ClockTime, _ change: @escaping (JournalValue?) -> Void) -> some View {
        let day = row.day
        let selection = Binding<Date> { time.date(on: day) } set: { change(.time(ClockTime($0))) }
        return DatePicker(row.factor.title.text, selection: selection, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .environment(\.locale, HeraLanguage.locale)
    }

    private func menu(_ value: JournalValue?, _ change: @escaping (JournalValue?) -> Void) -> some View {
        Menu {
            if !isTime(value) {
                Button(tr("Set a time", "Uhrzeit eintragen"), systemImage: "clock") { change(.time(row.factor.suggestedTime)) }
            }
            Button(tr("None that day", "An diesem Tag keines"), systemImage: "0.circle") { change(.no) }
            if row.own != nil {
                Button(tr("Remove answer", "Antwort entfernen"), systemImage: "arrow.uturn.backward", role: .destructive) { change(nil) }
            }
        } label: {
            Image(systemName: isTime(value) ? "ellipsis" : "clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.body)
                .frame(width: 38, height: 38)
                .background(Palette.raised, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(row.factor.title.text + ", " + tr("change the time", "Uhrzeit ändern"))
        .accessibilityValue(row.factor.text(value))
    }

    private func isTime(_ value: JournalValue?) -> Bool { if case .time? = value { true } else { false } }
}
