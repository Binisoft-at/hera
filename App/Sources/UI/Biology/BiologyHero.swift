import SwiftUI
import HeraCore

/// The number inside its dial, and in words what it means. Also the closing moment of the questionnaire.
struct BioAgeHeadline: View {
    let result: BioAgeResult
    /// "−0.4 since last week". nil without an earlier number.
    var change: Double?
    var changeText: String?

    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 78

    var body: some View {
        VStack(spacing: Space.medium) {
            dial
            words
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricID.biologicalAge.title)
        .accessibilityValue(spoken)
    }

    private var dial: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .top) {
                BioAgeDial(delta: result.delta, halfWidth: result.halfWidth80)
                    .frame(maxWidth: 330)
                    .padding(.top, 52)
                VStack(spacing: -4) {
                    Text(BioTexts.headline(result) ?? "–")
                        .font(.system(size: min(numberSize, 104), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Palette.text)
                    Text(tr("years", "Jahre")).font(.subheadline).foregroundStyle(Palette.label)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 210)
            }
            ends
        }
    }

    /// The words under the dial, so left and right don't need a guess.
    private var ends: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Label(tr("younger", "jünger"), systemImage: "arrow.left").foregroundStyle(Palette.better)
            Spacer(minLength: 0)
            if let age = result.calendarAge {
                Text(tr("Your age \(HeraFormat.number(age, decimals: 1))", "Dein Alter \(HeraFormat.number(age, decimals: 1))"))
                    .foregroundStyle(Palette.body)
            }
            Spacer(minLength: 0)
            Label(tr("older", "älter"), systemImage: "arrow.right").foregroundStyle(Palette.worse).labelStyle(TrailingIconLabelStyle())
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: 330)
    }

    private var words: some View {
        VStack(spacing: 6) {
            if let comparison = BioTexts.shortComparison(result) {
                Text(comparison).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
            }
            if let range = BioTexts.range(result) {
                Text(range).font(.subheadline).foregroundStyle(Palette.label)
            }
            if let changeText {
                Pill(text: changeText, symbol: changeSymbol, tint: YearsText.color(change)).padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var changeSymbol: String {
        guard let change, abs(change) >= 0.05 else { return "equal" }
        return change < 0 ? "arrow.down" : "arrow.up"
    }

    private var spoken: String {
        [result.rounded.map { tr("About \($0) years", "Ungefähr \($0) Jahre") }, BioTexts.comparison(result), BioTexts.range(result), changeText]
            .compactMap { $0 }.joined(separator: ". ")
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

/// Shown instead of a number: the reason in one sentence, and exactly what is missing.
struct BioMissingCard: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.large) {
                HStack(alignment: .top, spacing: Space.medium) {
                    SymbolBadge(symbol: "hourglass", size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Your number is on its way", "Deine Zahl entsteht noch")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        if let reason = BioTexts.status(result.status) {
                            Text(reason).font(.subheadline).foregroundStyle(Palette.body)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                progress
                steps
            }
        }
    }

    @ViewBuilder private var progress: some View {
        switch result.status {
        case .tooFewDays(let have, let need):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(min(have, need)), total: Double(max(need, 1))).tint(Palette.accent)
                Text(tr("\(have) of \(need) days", "\(have) von \(need) Tagen")).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
            }
        case .tooLittleData:
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: min(result.confidence, BioAgeEngine.minimumConfidence), total: BioAgeEngine.minimumConfidence).tint(Palette.accent)
                Text(tr("Confidence \(HeraFormat.number(result.confidence))%, needed are \(HeraFormat.number(BioAgeEngine.minimumConfidence))%",
                        "Sicherheit \(HeraFormat.number(result.confidence))\u{00A0}%, nötig sind \(HeraFormat.number(BioAgeEngine.minimumConfidence))\u{00A0}%"))
                    .font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private var steps: some View {
        if result.status == .needsBirthDay, !app.health.isMirror {
            Button(tr("Add my birthday", "Geburtstag eintragen"), systemImage: "birthday.cake") { app.open(.questionnaire) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
        } else if !result.gaps.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(tr("This helps most", "Das hilft am meisten")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.body)
                ForEach(result.gaps.prefix(5)) { gap in GapRow(gap: gap) }
            }
        }
    }
}

/// The warm invitation while no question has been answered.
struct QuestionnaireInvitation: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(spacing: Space.medium) {
                BuddyFigure(mood: .encouraging, size: 72)
                Text(tr("Tell Hera a little about you", "Erzähl Hera ein wenig von dir")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                Text(tr("Sleep, steps and pulse come from your watch. Food, smoking or stress only you know. Four minutes, and you can skip everything.",
                        "Schlaf, Schritte und Puls kennt deine Uhr. Essen, Rauchen oder Stress kennst nur du. Vier Minuten, und du kannst alles überspringen."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                PrimaryButton(title: tr("Let's start", "Los geht's")) { app.open(.questionnaire) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.small)
        }
    }
}

/// A very high blood pressure is shown alone, without years, until a normal reading follows.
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
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
                }
            }
        }
    }
}
