import SwiftUI
import HeraCore

/// One question as a card: what is asked, why, and large answers to tap.
struct QuestionCard: View {
    let question: BioQuestion
    @Binding var answers: BioAnswers
    /// The day the answers count from.
    let today: DayKey
    /// The food questions share one reason; it is written once.
    let showsReason: Bool
    let isDue: Bool
    /// Filled in from Apple Health and not touched yet.
    let isPrefilled: Bool
    var focus: FocusState<String?>.Binding

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                heading
                input
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(question.title.text).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            if let help = question.help { Text(help.text).font(.subheadline).foregroundStyle(Palette.body) }
            if showsReason {
                Label(question.why.text, systemImage: "questionmark.circle").font(.footnote).foregroundStyle(Palette.label)
            }
            if isDue, let day = answers[question.id]?.answeredOn {
                Pill(text: tr("Still true? From \(HeraFormat.day(day, withYear: true))", "Stimmt das noch? Vom \(HeraFormat.day(day, withYear: true))"),
                     symbol: "arrow.clockwise", tint: Palette.info)
            } else if isPrefilled {
                Pill(text: tr("Already known", "Schon bekannt"), symbol: "checkmark", tint: Palette.better)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var input: some View {
        switch question.kind {
        case .single, .multiple:
            VStack(spacing: Space.small) {
                ForEach(question.options ?? []) { option in choice(option) }
            }
        case .number:
            if let scale = question.scale {
                NumberDial(title: question.title.text, unit: question.input?.unit.text ?? "", scale: scale, value: number, key: question.id.rawValue, focus: focus)
            }
        case .date: BirthDayInput(day: date)
        case .month: MonthInput(day: date, today: today)
        }
    }

    private func choice(_ option: BioQuestion.Option) -> some View {
        let isChosen = answers[question.id]?.choices.contains(option.id) == true
        return ChoiceButton(title: option.title.text, isChosen: isChosen, isMultiple: question.kind == .multiple) {
            withAnimation(.snappy) { answers.toggle(option.id, in: question, on: today) }
        }
    }

    private var number: Binding<Double?> {
        Binding { answers[question.id]?.number } set: { new in
            guard new != answers[question.id]?.number else { return }
            answers[question.id] = new.map { .number($0, on: today) }
        }
    }

    private var date: Binding<DayKey?> {
        Binding { answers[question.id]?.date } set: { new in
            guard new != answers[question.id]?.date else { return }
            answers[question.id] = new.map { .date($0, on: today) }
        }
    }
}

/// A wide answer. The circle or square says whether one or several can be chosen.
struct ChoiceButton: View {
    let title: String
    let isChosen: Bool
    let isMultiple: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.medium) {
                Image(systemName: symbol).font(.title3).foregroundStyle(isChosen ? Palette.accent : Palette.axis).contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.body.weight(isChosen ? .semibold : .regular))
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isChosen ? Palette.accent.opacity(0.13) : Palette.raised, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Space.smallCorner, style: .continuous).strokeBorder(Palette.accent.opacity(isChosen ? 0.7 : 0), lineWidth: 1.5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isChosen)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var symbol: String {
        if isMultiple { return isChosen ? "checkmark.square.fill" : "square" }
        return isChosen ? "checkmark.circle.fill" : "circle"
    }
}

/// The wheel only appears after a tap, so a birthday nobody chose is never saved.
private struct BirthDayInput: View {
    @Binding var day: DayKey?

    private var earliest: Date { DayKey(year: DayKey(Date()).year - 110, month: 1, day: 1).start() }

    var body: some View {
        if let day {
            VStack(spacing: Space.small) {
                DatePicker(tr("Birthday", "Geburtstag"), selection: selection(day), in: earliest...Date(), displayedComponents: .date)
                    .labelsHidden()
                    #if os(iOS)
                    .datePickerStyle(.wheel)
                    #endif
                    .environment(\.locale, HeraLanguage.locale)
                if let age = Profile(birthDay: day).age(on: DayKey(Date())) {
                    Text(tr("\(age) years old", "\(age) Jahre alt")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.body).monospacedDigit().contentTransition(.numericText())
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            ChoiceButton(title: tr("Choose date", "Datum wählen"), isChosen: false, isMultiple: false) {
                day = DayKey(year: DayKey(Date()).year - 40, month: 1, day: 1)
            }
        }
    }

    private func selection(_ day: DayKey) -> Binding<Date> {
        Binding { day.start() } set: { self.day = DayKey($0) }
    }
}

/// Month and year are enough for "When did you stop?".
private struct MonthInput: View {
    @Binding var day: DayKey?
    let today: DayKey

    var body: some View {
        if let day {
            HStack(spacing: Space.small) {
                Picker(tr("Month", "Monat"), selection: month(day)) {
                    ForEach(1...12, id: \.self) { month in Text(HeraFormat.month(month)).tag(month) }
                }
                Picker(tr("Year", "Jahr"), selection: year(day)) {
                    ForEach(years, id: \.self) { year in Text(verbatim: String(year)).tag(year) }
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Palette.accent)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Palette.raised, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        } else {
            ChoiceButton(title: tr("Choose month", "Monat wählen"), isChosen: false, isMultiple: false) { self.day = today.monthStart }
        }
    }

    private var years: [Int] { Array((today.year - 80...today.year).reversed()) }

    private func month(_ day: DayKey) -> Binding<Int> { Binding { day.month } set: { set(day.year, $0) } }
    private func year(_ day: DayKey) -> Binding<Int> { Binding { day.year } set: { set($0, day.month) } }

    /// A month in the future becomes the present one.
    private func set(_ year: Int, _ month: Int) { day = min(DayKey(year: year, month: month, day: 1), today.monthStart) }
}

/// After the hardest answers: kind words and a number to call. No diagnosis, no alarm.
struct SupportCard: View {
    var showsHera = true

    @Environment(\.buddyPresence) private var presence

    var body: some View {
        HeraCard {
            BuddyCard(mood: .supportive, title: BioTexts.supportTitle, text: BioTexts.support) {
                #if os(iOS)
                // Without a certain number for the country there is no button.
                if let number = HelpNumbers.current.crisis?.number, let url = URL(string: "tel:" + HelpNumbers.dial(number)) {
                    Link(destination: url) { Label(tr("Call \(number)", "\(number) anrufen"), systemImage: "phone.fill").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
                        .tint(Palette.accent)
                }
                #endif
            }
        }
        .environment(\.buddyPresence, showsHera ? presence : .quiet)
    }
}
