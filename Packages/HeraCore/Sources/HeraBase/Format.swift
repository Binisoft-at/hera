import Foundation

/// Numbers as people read them, in the app's language. Written by hand so Linux tests and devices agree.
public enum HeraFormat {
    /// "12,480" in English, "12.480" in German; a real minus sign.
    public static func number(_ value: Double, decimals: Int = 0) -> String {
        guard value.isFinite else { return "–" }
        let text = String(format: "%.\(max(0, decimals))f", abs(value))
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let digits = Array(parts[0])
        var grouped = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { grouped += HeraLanguage.isGerman ? "." : "," }
            grouped.append(digit)
        }
        let isZero = !text.contains { $0 != "0" && $0 != "." }
        let sign = value < 0 && !isZero ? "−" : ""
        return parts.count > 1 ? sign + grouped + (HeraLanguage.isGerman ? "," : ".") + parts[1] : sign + grouped
    }

    /// "+1.2", "−0.4", "0.0".
    public static func signed(_ value: Double, decimals: Int = 0) -> String {
        let text = number(value, decimals: decimals)
        let isZero = !text.contains { $0.isNumber && $0 != "0" }
        return value > 0 && !isZero ? "+" + text : text
    }

    /// "7h 32m", "45m", "−1h 5m".
    public static func duration(minutes: Double) -> String {
        guard minutes.isFinite, abs(minutes) < 1e9 else { return "–" }
        let total = Int(abs(minutes).rounded())
        let sign = minutes < 0 && total > 0 ? "−" : ""
        let hours = total / 60, rest = total % 60
        if hours == 0 { return "\(sign)\(rest)m" }
        return rest == 0 ? "\(sign)\(hours)h" : "\(sign)\(hours)h \(rest)m"
    }

    /// "48 to 69 ms": two values that are already texts. A unit both share is said once, "7h 25m to 8h 40m" stays as it is.
    public static func span(_ low: String, _ high: String) -> String {
        guard low != high else { return low }
        let first = sharedUnit(low, high).map { String(low.dropLast($0.count)) } ?? low
        return tr("\(first) to \(high)", "\(first) bis \(high)")
    }

    /// " ms" when both end with it. Nothing for "7h 25m".
    private static func sharedUnit(_ low: String, _ high: String) -> Substring? {
        let unit = low.drop { $0.isNumber || ".,−+".contains($0) }
        return unit.first?.isWhitespace == true && high.hasSuffix(unit) && !unit.contains { $0.isASCII && $0.isNumber } ? unit : nil
    }

    /// "1,820 / 2,400 kcal": how much of something. A unit both share is said once.
    public static func ratio(_ done: String, _ all: String) -> String {
        let unit = sharedUnit(done, all) ?? (done.hasSuffix("%") && all.hasSuffix("%") ? "%" : "")
        return String(done.dropLast(unit.count)) + "\u{00A0}/\u{00A0}" + all
    }

    private static let monthsEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                                   "October", "November", "December"]
    private static let monthsDE = ["Jänner", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                                   "Oktober", "November", "Dezember"]
    private static let daysEN = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    private static let daysDE = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]

    public static func month(_ month: Int) -> String {
        (HeraLanguage.isGerman ? monthsDE : monthsEN)[min(max(month, 1), 12) - 1]
    }

    /// 1 = Monday.
    public static func weekday(_ weekday: Int) -> String {
        (HeraLanguage.isGerman ? daysDE : daysEN)[min(max(weekday, 1), 7) - 1]
    }

    public static func shortWeekday(_ weekday: Int) -> String {
        String(self.weekday(weekday).prefix(HeraLanguage.isGerman ? 2 : 3))
    }

    /// "22 December" or "22. Dezember".
    public static func day(_ day: DayKey, withYear: Bool = false) -> String {
        let c = day.civil
        let text = HeraLanguage.isGerman ? "\(c.day). \(month(c.month))" : "\(c.day) \(month(c.month))"
        return withYear ? text + " \(c.year)" : text
    }

    /// "1–7 December", "1.–7. Dezember", "28 November – 4 December". Different years are always both named.
    public static func days(_ from: DayKey, _ to: DayKey, withYear: Bool = false) -> String {
        let end = day(to, withYear: withYear || from.year != to.year)
        if from == to { return end }
        guard from.year == to.year else { return day(from, withYear: true) + " – " + end }
        guard from.month == to.month else { return day(from) + " – " + end }
        return "\(from.civil.day)" + (HeraLanguage.isGerman ? ".–" : "–") + end
    }

    /// "Today", "Yesterday", "Tuesday", or the date.
    public static func relativeDay(_ day: DayKey, today: DayKey) -> String {
        switch today - day {
        case 0: tr("Today", "Heute")
        case 1: tr("Yesterday", "Gestern")
        case 2...6: weekday(day.weekday)
        default: self.day(day, withYear: day.year != today.year)
        }
    }
}
