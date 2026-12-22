import SwiftUI
import HeraCore

/// A large number with two round buttons, a slider where it helps, and the keyboard for everyone who knows the value.
struct NumberDial: View {
    /// What is being set, for VoiceOver.
    let title: String
    let unit: String
    let scale: NumberScale
    @Binding var value: Double?
    /// Shown while there is no value, for example the last one.
    var placeholder = "–"
    /// Names this field for the focus of the page.
    let key: String
    var focus: FocusState<String?>.Binding

    @State private var text = ""
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 46

    var body: some View {
        VStack(spacing: Space.small) {
            HStack(spacing: Space.medium) {
                button(up: false)
                number
                button(up: true)
            }
            if showsSlider { slider }
            if isOutside {
                Text(scale.limitsText(unit: unit)).font(.footnote).foregroundStyle(Palette.body)
            }
        }
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { text = written(value) }
        .onChange(of: value) { _, new in
            // While somebody types, their text leads and is never rewritten.
            if !isFocused { text = written(new) }
        }
        .onChange(of: isFocused) { _, isOn in
            if !isOn, value != nil { text = written(value) }
        }
        .onChange(of: text) { _, new in
            guard isFocused else { return }
            value = NumberScale.parse(new).flatMap { scale.accepts($0) ? $0 : nil }
        }
    }

    private var isFocused: Bool { focus.wrappedValue == key }

    private func written(_ value: Double?) -> String { value.map { scale.text($0) } ?? "" }

    /// A number was typed that can't be right, for example 700 kg.
    private var isOutside: Bool {
        guard let typed = NumberScale.parse(text) else { return !text.isEmpty }
        return !scale.accepts(typed)
    }

    private var number: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            field
            if !unit.isEmpty { Text(unit).font(.title3).foregroundStyle(Palette.label) }
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onTapGesture { focus.wrappedValue = key }
    }

    private var field: some View {
        TextField(title, text: $text, prompt: Text(placeholder).foregroundStyle(Palette.axis))
            .textFieldStyle(.plain)
            .font(.system(size: min(numberSize, 72), weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Palette.text)
            .multilineTextAlignment(.center)
            .fixedSize()
            .focused(focus, equals: key)
            #if os(iOS)
            .keyboardType(scale.decimals > 0 ? .decimalPad : .numberPad)
            #endif
            .accessibilityLabel(title)
    }

    private func button(up: Bool) -> some View {
        Button {
            focus.wrappedValue = nil
            value = scale.stepped(value, up: up)
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 52, height: 52)
                .background(Palette.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(up ? tr("More: \(title)", "Mehr: \(title)") : tr("Less: \(title)", "Weniger: \(title)"))
        .accessibilityValue(value.map { scale.text($0) + " " + unit } ?? tr("not set", "nicht gesetzt"))
    }

    /// Only for short scales. On a long one, half a finger's width would be ten kilos.
    private var showsSlider: Bool { (scale.limits.upperBound - scale.limits.lowerBound) / scale.step <= 120 }

    private var slider: some View {
        Slider(value: sliderValue, in: scale.limits, label: { Text(title) })
            .tint(Palette.accent)
            .labelsHidden()
            .opacity(value == nil ? 0.5 : 1)
            .accessibilityHidden(true)
    }

    private var sliderValue: Binding<Double> {
        Binding { value ?? scale.start } set: { new in
            focus.wrappedValue = nil
            value = scale.clean((new / scale.step).rounded() * scale.step)
        }
    }
}
