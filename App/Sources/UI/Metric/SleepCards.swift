import SwiftUI
import HeraCore

/// What the reasons above don't say: the longest stretch and the heart at night.
struct SleepDetailsCard: View {
    let night: SleepNight

    var body: some View {
        MetricPanel(tr("In detail", "Im Detail")) {
            ValueRow(title: tr("Longest stretch without waking", "Längste Zeit ohne Aufwachen"), value: HeraFormat.duration(minutes: night.longestStretchMinutes),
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
                MetricNote(tr("Also recorded by \(names). Hera uses one source per night and never adds them up.",
                              "Auch aufgezeichnet von \(names). Hera nimmt eine Quelle pro Nacht und zählt nie zusammen."))
            }
        }
    }
}

/// Fourteen nights above and below the need, and how even the days are. On their own pages the number and its sentence already stand
/// at the top.
struct SleepBankCard: View {
    let night: SleepNight
    @Environment(AppModel.self) private var app

    var body: some View {
        MetricPanel(MetricID.sleepBank.title, detail: night.bank.title, info: SleepAbout.bank) {
            if !night.bank.nights.isEmpty { SleepBankBars(nights: Array(night.bank.nights.suffix(14))) }
            if !app.isOnPage(of: .sleepBank) || night.bank.nights.isEmpty {
                MetricNote(night.bank.explanation)
                Hairline()
                MetricLink(metric: .sleepBank, title: tr("Balance", "Stand"), value: MetricID.sleepBank.text(night.bank.balanceHours))
            }
        }
        let rhythm = night.regularity, isOwnPage = app.isOnPage(of: .sleepRegularity)
        MetricPanel(MetricID.sleepRegularity.title, detail: rhythm.level?.title, info: SleepAbout.regularity) {
            if !isOwnPage {
                MetricLink(metric: .sleepRegularity, title: tr("Last two weeks", "Letzte zwei Wochen"), value: MetricID.sleepRegularity.text(rhythm.index))
            }
            if !isOwnPage || rhythm.index == nil || rhythm.bedtimeSpread == nil { MetricNote(rhythm.explanation) }
            if let bedtime = rhythm.bedtimeSpread {
                ValueRow(title: tr("Bedtime varies by", "Einschlafen schwankt um"), value: "±" + HeraFormat.duration(minutes: bedtime))
            }
            if let wake = rhythm.wakeSpread {
                ValueRow(title: tr("Waking up varies by", "Aufwachen schwankt um"), value: "±" + HeraFormat.duration(minutes: wake))
            }
        }
    }
}

/// One bar per night: up is more than needed, down is less. The line in the middle is the need.
private struct SleepBankBars: View {
    let nights: [SleepBank.Night]

    var body: some View {
        let most = max(nights.map { abs($0.balanceMinutes) }.max() ?? 0, 60)
        VStack(spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                ForEach(nights) { night in bar(night, most) }
            }
            .frame(height: 96)
            .background { Rectangle().fill(Palette.track).frame(height: 1) }
            HStack {
                if let first = nights.first { Text(HeraFormat.day(first.day)) }
                Spacer()
                if let last = nights.last { Text(HeraFormat.day(last.day)) }
            }
            .font(.caption2)
            .foregroundStyle(Palette.axis)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Sleep against need, last \(nights.count) nights", "Schlaf und Bedarf, letzte \(nights.count) Nächte"))
        .accessibilityValue(spoken)
    }

    private func bar(_ night: SleepBank.Night, _ most: Double) -> some View {
        let isMore = night.balanceMinutes >= 0
        let height = max(3, 46 * abs(night.balanceMinutes) / most)
        return VStack(spacing: 0) {
            Color.clear.overlay(alignment: .bottom) {
                if isMore { UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3).fill(ScoreKind.sleep.gradient[0]).frame(height: height) }
            }
            Color.clear.overlay(alignment: .top) {
                if !isMore { UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3).fill(ScoreKind.sleep.gradient[1].opacity(0.6)).frame(height: height) }
            }
        }
        .frame(maxWidth: 22)
        .frame(maxWidth: .infinity)
    }

    private var spoken: String {
        let less = nights.filter { $0.balanceMinutes < 0 }.count
        return tr("\(less) nights below, \(nights.count - less) at or above", "\(less) Nächte darunter, \(nights.count - less) darüber oder gleich")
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
