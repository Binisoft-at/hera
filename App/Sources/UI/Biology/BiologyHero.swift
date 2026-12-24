import SwiftUI
import HeraCore

/// The number in its ring, and in words what it means. Also the closing moment of the questionnaire.
struct BioAgeHeadline: View {
    let result: BioAgeResult
    /// "−0.4 since last week". nil without an earlier number.
    var change: Double?
    var changeText: String?

    var body: some View {
        VStack(spacing: Space.medium) {
            AgeRingView(ring: AgeRing(result), number: result.rounded, ownAge: result.ownAgeText)
            BioAgeWords(result: result, change: change, changeText: changeText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// How far from the own age, and how that changed. Speaks for the ring next to it too.
struct BioAgeWords: View {
    let result: BioAgeResult
    var change: Double?
    var changeText: String?
    var alignment = HorizontalAlignment.center
    var font = Font.title2.weight(.semibold)

    /// "18 is the lowest value Hera shows" is a sentence and no headline.
    private static let longest = 28

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            if let comparison = BioTexts.shortComparison(result) {
                Text(comparison).font(comparison.count > Self.longest ? .subheadline.weight(.medium) : font).foregroundStyle(Palette.text)
            }
            if let changeText {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: YearsText.symbol(change) ?? "equal").imageScale(.small)
                    Text(HeraFormat.withoutSign(changeText))
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(YearsText.color(change))
            }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricID.biologicalAge.title)
        .accessibilityValue(Self.spoken(result, changeText))
    }

    /// The whole sentences; the page shows them as a ring and a few words.
    static func spoken(_ result: BioAgeResult, _ changeText: String?) -> String {
        [result.rounded.map { tr("About \($0) years", "Ungefähr \($0) Jahre") }, BioTexts.comparison(result), BioTexts.range(result), changeText]
            .compactMap { $0 }.joined(separator: ". ")
    }
}

extension BioAgeResult {
    /// The mark at the top of the ring.
    var ownAgeText: String? {
        calendarAge.map { tr("Your age \(HeraFormat.number($0, decimals: 1))", "Dein Alter \(HeraFormat.number($0, decimals: 1))") }
    }

    /// "As of 21 December · new in 3 days". An older week says nothing about the next number.
    func standText(isToday: Bool) -> String {
        let day = HeraFormat.day(computedOn), stand = tr("As of \(day)", "Stand \(day)")
        return isToday ? stand + " · " + BioWeek.nextUpdateText(from: BioWeek.day(at: Date())) : stand
    }
}

/// Range, pace and confidence below the ring. With very large text one below the other.
struct BioAgeFacts: View {
    let result: BioAgeResult
    /// Weeks with a number so far, for the pace that needs twelve of them.
    let weeks: Int

    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Fact: Identifiable {
        let title: String
        let value: String
        let word: String
        let tint: Color
        var id: String { title }
    }

    private var facts: [Fact] {
        let pace = result.pace
        return [Fact(title: tr("Range", "Spanne"), value: BioTexts.shortRange(result) ?? "–", word: tr("likely", "wahrscheinlich"), tint: Palette.label),
                Fact(title: tr("Pace", "Tempo"), value: pace.map(BioTexts.pace) ?? "\(min(weeks, BioPace.minimumWeeks))/\(BioPace.minimumWeeks)",
                     word: pace.map(BioTexts.paceWord) ?? tr("weeks", "Wochen"), tint: pace.map(\.tint) ?? Palette.label),
                Fact(title: tr("Confidence", "Sicherheit"), value: ConfidenceBar.percent(result.confidence),
                     word: result.confidenceLevel.title.lowercased(), tint: result.confidenceLevel.tint)]
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: Space.small) {
                ForEach(facts) { fact in ValueRow(title: fact.title, value: fact.value, note: fact.word) }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(facts) { fact in
                    if fact.id != facts.first?.id { Rectangle().fill(Palette.hairline).frame(width: 1) }
                    column(fact)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func column(_ fact: Fact) -> some View {
        VStack(spacing: 3) {
            Text(fact.title).font(.caption).foregroundStyle(Palette.label)
            ShortText(fact.value).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Text(fact.word).font(.caption.weight(.medium)).foregroundStyle(fact.tint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The Biological Age on the Biology tab: the small ring and the few words next to it. Opens the page with history and reasons.
struct BioAgeTabCard: View {
    let result: BioAgeResult
    let weeks: Int
    var changeText: String?

    @ScaledMetric(relativeTo: .subheadline) private var signWidth: CGFloat = 20
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.small) {
                Button { app.open(.metric(.biologicalAge)) } label: { content.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(MetricID.biologicalAge.title)
                    .accessibilityValue(spoken)
                    .accessibilityHint(tr("Shows history and reasons", "Zeigt Verlauf und Gründe"))
                    .accessibilityAction { app.open(.metric(.biologicalAge)) }
                if !app.isToday { ShowTodayButton() }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text(MetricID.biologicalAge.title).font(.headline).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            if typeSize.isAccessibilitySize {
                VStack(spacing: Space.medium) {
                    ring
                    VStack(alignment: .leading, spacing: Space.small) {
                        comparison
                        signs
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                ViewThatFits(in: .horizontal) {
                    wide.frame(minWidth: 560)
                    HStack(spacing: Space.large) {
                        ring
                        VStack(alignment: .leading, spacing: Space.small) {
                            comparison
                            signs
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text(result.standText(isToday: app.isToday)).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// iPad and Mac: the facts get their columns instead of small symbols.
    private var wide: some View {
        HStack(spacing: Space.large) {
            ring
            comparison
            Spacer(minLength: Space.large)
            BioAgeFacts(result: result, weeks: weeks).frame(width: 300)
        }
    }

    private var ring: some View { AgeRingView(ring: AgeRing(result), number: result.rounded, size: .card) }

    private var comparison: some View {
        Text(BioTexts.shortComparison(result) ?? "–")
            .font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
            .multilineTextAlignment(.leading)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var signs: some View {
        if let range = BioTexts.shortRange(result) { sign(symbol: "arrow.left.and.right", tr("\(range) years", "\(range) Jahre")) }
        if let pace = result.pace { sign(symbol: "speedometer", BioTexts.pace(pace) + " " + BioTexts.paceWord(pace)) }
        sign(symbol: "checkmark.seal", ConfidenceBar.percent(result.confidence) + tr(" sure", " sicher"))
    }

    private func sign(symbol: String, _ text: String) -> some View {
        HStack(spacing: Space.small) {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(Palette.label).frame(width: signWidth)
            Text(text).foregroundStyle(Palette.body).monospacedDigit().minimumScaleFactor(0.8)
        }
        .font(.subheadline)
        .lineLimit(1)
    }

    private var spoken: String {
        [BioAgeWords.spoken(result, changeText), result.pace.map { tr("Pace of ageing", "Tempo des Alterns") + " " + BioTexts.pace($0) + ", " + BioTexts.paceWord($0) },
         BioTexts.confidence(result), result.standText(isToday: app.isToday)].compactMap { $0 }.joined(separator: ". ")
    }
}

/// Back from an older week, below the number that belongs to it.
struct ShowTodayButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { withAnimation(.snappy) { app.day = DayKey(Date()) } } label: {
            Text(tr("Show today", "Heute zeigen")).font(.footnote.weight(.medium)).foregroundStyle(Palette.accent)
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -Space.medium)
    }
}

/// Shown instead of a number, with the ring in the same place: how much is there already, why there is none yet, and what helps.
struct BioMissingCard: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(spacing: Space.large) {
                ring
                VStack(spacing: 6) {
                    if let title = BioTexts.missingTitle(result.status) { Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text) }
                    if let text = BioTexts.missing(result.status) { Text(text).font(.subheadline).foregroundStyle(Palette.body) }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                step
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var ring: some View {
        switch result.status {
        case .tooFewDays(let have, let need):
            WaitingRing(share: Double(have) / Double(max(need, 1)), value: "\(min(have, need))/\(need)", caption: tr("days", "Tage"))
        case .tooLittleData:
            WaitingRing(share: result.confidence / BioAgeEngine.minimumConfidence, value: ConfidenceBar.percent(result.confidence),
                        caption: tr("of \(ConfidenceBar.percent(BioAgeEngine.minimumConfidence))", "von \(ConfidenceBar.percent(BioAgeEngine.minimumConfidence))"))
        case .needsBirthDay: WaitingRing(symbol: "birthday.cake")
        case .tooYoung: WaitingRing(value: "18+")
        case .pregnancy: WaitingRing(symbol: "pause")
        case .unavailable, .ready: WaitingRing(symbol: "exclamationmark.triangle")
        }
    }

    @ViewBuilder private var step: some View {
        switch result.status {
        case .needsBirthDay:
            if !app.health.isMirror {
                PrimaryButton(title: tr("Add my birthday", "Geburtstag eintragen")) { app.open(.profile) }
            }
        case .tooFewDays, .tooLittleData:
            if !result.gaps.isEmpty || !result.items.isEmpty { gaps }
        case .tooYoung, .pregnancy, .unavailable, .ready: EmptyView()
        }
    }

    private var gaps: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Hairline()
            if !result.gaps.isEmpty {
                Text(tr("This helps most", "Das hilft am meisten")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.body)
                ForEach(result.gaps.prefix(3)) { gap in GapRow(gap: gap) }
            }
            if !result.items.isEmpty {
                Button { app.open(.confidence) } label: {
                    Text(tr("See all values", "Alle Werte ansehen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.bottom, -Space.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The warm invitation while no question has been answered.
struct QuestionnaireInvitation: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            BuddyCard(mood: .encouraging, title: tr("Tell Hera a little about you", "Erzähl Hera ein wenig von dir"),
                      text: tr("Sleep, steps and pulse come from your watch. Food, smoking or stress only you know. Four minutes, and you can skip everything.",
                               "Schlaf, Schritte und Puls kennt deine Uhr. Essen, Rauchen oder Stress kennst nur du. Vier Minuten, und du kannst alles überspringen.")) {
                PrimaryButton(title: tr("Answer the questions", "Fragen beantworten")) { app.open(.questionnaire) }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// A very high blood pressure is shown alone, without years and without Hera, until a normal reading follows.
struct UrgentPressureCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Label(tr("First your blood pressure", "Zuerst dein Blutdruck"), systemImage: "heart.text.clipboard")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.text)
                Text(BioNote.veryHighBloodPressure.text).font(.body).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                if !app.health.isMirror {
                    Button(tr("Measure again", "Noch einmal messen"), systemImage: "plus") { app.open(.newMeasurement(.systolic)) }
                        .buttonStyle(.hera)
                }
            }
        }
    }
}
