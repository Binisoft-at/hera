import SwiftUI
import HeraCore

/// What the reasons above don't say: the longest stretch and the heart at night.
struct SleepDetailsCard: View {
    let night: SleepNight

    var body: some View {
        MetricPanel(tr("In detail", "Im Detail")) {
            ValueRow(title: tr("Longest stretch without waking", "Längste Zeit ohne Aufwachen"),
                     value: night.longestStretchMinutes.map { HeraFormat.duration(minutes: $0) } ?? tr("Not measured", "Nicht gemessen"),
                     symbol: "arrow.left.and.right", tint: ScoreKind.sleep.ink)
            if let dip = night.heartRateDip {
                Hairline()
                MetricLink(metric: .heartRateDip, value: MetricID.heartRateDip.text(dip),
                           note: tr("Below your heart rate of the day before", "Unter deinem Puls vom Tag davor"))
            }
            if night.usesNote {
                MetricNote(tr("The time to fall asleep counts from the times you entered.", "Die Einschlafdauer zählt ab den Zeiten, die du eingetragen hast."))
            }
            if !night.otherSourceNames.isEmpty {
                let names = night.otherSourceNames.joined(separator: ", ")
                MetricNote(tr("Also recorded by \(names). Hera uses one source for the same sleep and never adds them up.",
                              "Auch aufgezeichnet von \(names). Hera nimmt für denselben Schlaf nur eine Quelle und zählt nie zusammen."))
            }
        }
    }
}

/// Fourteen nights above and below the need. On the bank's own page the number and its sentence already stand at the top.
struct SleepBankCard: View {
    let night: SleepNight
    @Environment(\.openMetric) private var openMetric

    var body: some View {
        let bank = night.bank, isOwnPage = openMetric == .sleepBank
        MetricPanel(isOwnPage ? tr("Night by night", "Nacht für Nacht") : MetricID.sleepBank.title,
                    detail: isOwnPage ? tr("Up: more than needed. Down: less.", "Nach oben: mehr als gebraucht. Nach unten: weniger.") : bank.title,
                    info: SleepAbout.bank) {
            if !bank.nights.isEmpty { SleepBankBars(nights: Array(bank.nights.suffix(14))) }
            if !isOwnPage || bank.nights.isEmpty {
                MetricNote(bank.explanation)
                Hairline()
                MetricLink(metric: .sleepBank, title: tr("Balance", "Stand"), value: MetricID.sleepBank.text(bank.balanceHours))
            }
        }
    }
}

/// How even the days are.
struct SleepRhythmCard: View {
    let night: SleepNight
    @Environment(\.openMetric) private var openMetric

    var body: some View {
        let rhythm = night.regularity, isOwnPage = openMetric == .sleepRegularity
        let isMissing = rhythm.index == nil || rhythm.bedtimeSpread == nil
        MetricPanel(isOwnPage ? tr("Falling asleep and waking up", "Einschlafen und Aufwachen") : MetricID.sleepRegularity.title,
                    detail: isOwnPage ? nil : rhythm.level?.title, info: SleepAbout.regularity) {
            if !isOwnPage {
                MetricLink(metric: .sleepRegularity, title: tr("Last two weeks", "Letzte zwei Wochen"), value: MetricID.sleepRegularity.text(rhythm.index))
            }
            if !isOwnPage || isMissing { MetricNote(rhythm.explanation) }
            if rhythm.bedtimeSpread != nil || rhythm.wakeSpread != nil {
                if !isOwnPage || isMissing { Hairline() }
                VStack(spacing: 0) {
                    if let bedtime = rhythm.bedtimeSpread {
                        ValueRow(title: tr("Bedtime varies by", "Einschlafen schwankt um"), value: "±" + HeraFormat.duration(minutes: bedtime))
                    }
                    if let wake = rhythm.wakeSpread {
                        ValueRow(title: tr("Waking up varies by", "Aufwachen schwankt um"), value: "±" + HeraFormat.duration(minutes: wake))
                    }
                }
            }
        }
    }
}

/// One bar per night: up is more than needed, down is less. The line is the need, and the two longest bars have their amount beside them.
private struct SleepBankBars: View {
    let nights: [SleepBank.Night]

    private static let height: CGFloat = 96

    var body: some View {
        let above = max(nights.map(\.balanceMinutes).max() ?? 0, 0), below = max(-(nights.map(\.balanceMinutes).min() ?? 0), 0)
        // At least one hour, so that a few minutes don't look like much.
        let scale = Self.height / CGFloat(max(above + below, 60))
        let top = Self.height * CGFloat(above + below > 0 ? above / (above + below) : 0.5)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Space.small) {
                HStack(spacing: 4) {
                    ForEach(nights) { night in bar(night, scale, top: top) }
                }
                .background(alignment: .top) { Rectangle().fill(Palette.axis).frame(height: 1).offset(y: top) }
                VStack(alignment: .trailing, spacing: 0) {
                    if above > 0 { amount(above) }
                    Spacer(minLength: 0)
                    if below > 0 { amount(-below) }
                }
            }
            .frame(height: Self.height)
            HStack {
                if let first = nights.first { Text(HeraFormat.day(first.day)) }
                Spacer()
                if let last = nights.last { Text(HeraFormat.day(last.day)) }
            }
        }
        .font(.caption2)
        .foregroundStyle(Palette.axis)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Sleep against need, last \(nights.count) nights", "Schlaf und Bedarf, letzte \(nights.count) Nächte"))
        .accessibilityValue(spoken)
    }

    private func amount(_ minutes: Double) -> some View {
        Text(MetricID.sleepBank.text(minutes / 60)).monospacedDigit().lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The bars start at the line, `top` below the upper edge.
    private func bar(_ night: SleepBank.Night, _ scale: CGFloat, top: CGFloat) -> some View {
        let isMore = night.balanceMinutes >= 0, height = max(3, scale * CGFloat(abs(night.balanceMinutes)))
        let shape = UnevenRoundedRectangle(topLeadingRadius: isMore ? 3 : 0, bottomLeadingRadius: isMore ? 0 : 3,
                                           bottomTrailingRadius: isMore ? 0 : 3, topTrailingRadius: isMore ? 3 : 0)
        return shape
            // One colour: up or down already says it.
            .fill(ScoreKind.sleep.ink)
            .frame(maxWidth: 22)
            .frame(height: height)
            .offset(y: isMore ? top - height : top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var spoken: String {
        let less = nights.filter { $0.balanceMinutes < 0 }.count
        return tr("Less than needed: \(less), enough or more: \(nights.count - less)", "Weniger als gebraucht: \(less), genug oder mehr: \(nights.count - less)")
    }
}

/// When to go to bed tonight.
struct BedtimeCard: View {
    let plan: BedtimePlan

    var body: some View {
        MetricPanel(tr("Tonight", "Heute Abend")) {
            MetricFacts(facts: [
                MetricFact(title: tr("Wind down", "Runterkommen"), value: time(plan.windDown)),
                MetricFact(title: tr("Lights out", "Licht aus"), value: time(plan.lightsOut)),
                MetricFact(title: plan.hasAlarm ? tr("Alarm", "Wecker") : tr("Wake up", "Aufwachen"), value: time(plan.wake)),
            ])
            MetricNote(plan.lateHint(now: Date()) ?? plan.explanation)
        }
    }

    private func time(_ date: Date) -> String { ClockTime(date, timeZone: plan.timeZone).text }
}
