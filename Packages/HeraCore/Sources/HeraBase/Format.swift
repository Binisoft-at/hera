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

    /// "4 ms" of "+4 ms" or "−4 ms", for a number next to an arrow: that one says more or less already.
    public static func withoutSign(_ text: String) -> String {
        text.hasPrefix("+") || text.hasPrefix("−") ? String(text.dropFirst()) : text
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

    /// "48–69 ms": two values that are already texts. A unit both share is said once. With room around the dash where an end has more than
    /// digits: "7h 25m – 8h 40m", "−0.5 – +0.5 °C".
    public static func span(_ low: String, _ high: String) -> String {
        guard low != high else { return low }
        let unit = sharedUnit(low, high), first = low.dropLast(unit.count)
        let isTight = !first.isEmpty && (first + high.dropLast(unit.count)).allSatisfy { $0.isNumber || ".,:".contains($0) }
        return "\(first)\(isTight ? "–" : " – ")\(high)"
    }

    /// " ms" or "%" when both end with it. Nothing for "7h 25m".
    private static func sharedUnit(_ low: String, _ high: String) -> Substring {
        let unit = low.drop { $0.isNumber || ".,−+".contains($0) }
        guard unit == "%" || unit.first?.isWhitespace == true, high.hasSuffix(unit), !unit.contains(where: { $0.isASCII && $0.isNumber }) else { return "" }
        return unit
    }

    /// "1,820 / 2,400 kcal": how much of something. A unit both share is said once.
    public static func ratio(_ done: String, _ all: String) -> String {
        String(done.dropLast(sharedUnit(done, all).count)) + "\u{00A0}/\u{00A0}" + all
    }

    /// "3/5", and "5/5 ✓" when nothing is left.
    public static func count(_ done: Int, of all: Int) -> String { "\(done)/\(all)" + (all > 0 && done >= all ? "\u{00A0}✓" : "") }

    private static let monthsEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                                   "October", "November", "December"]
    private static let monthsDE = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                                   "Oktober", "November", "Dezember"]
    private static let daysEN = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    private static let daysDE = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]

    public static func month(_ month: Int) -> String {
        guard HeraLanguage.isGerman else { return monthsEN[min(max(month, 1), 12) - 1] }
        return month <= 1 && (HeraRegion.current ?? "AT") == "AT" ? "Jänner" : monthsDE[min(max(month, 1), 12) - 1]
    }

    /// "December 22" in the US and Canada, "22 December" everywhere else.
    private static var isMonthFirst: Bool { !HeraLanguage.isGerman && HeraRegion.isOne(of: "US", "CA") }

    private static func date(_ day: String, _ month: String, _ year: Int?) -> String {
        if isMonthFirst { return "\(month) \(day)" + (year.map { ", \($0)" } ?? "") }
        return day + (HeraLanguage.isGerman ? ". " : " ") + month + (year.map { " \($0)" } ?? "")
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
        date("\(day.dayOfMonth)", month(day.month), withYear ? day.year : nil)
    }

    /// "22 Dec", "22. Dez.", with the year when it isn't this one.
    public static func shortDay(_ day: DayKey, today: DayKey) -> String {
        let name = month(day.month), isLong = name.count > 4
        return date("\(day.dayOfMonth)", isLong ? String(name.prefix(3)) + (HeraLanguage.isGerman ? "." : "") : name, day.year == today.year ? nil : day.year)
    }

    /// "1–7 December", "1.–7. Dezember", "28 November – 4 December". Different years are always both named.
    public static func days(_ from: DayKey, _ to: DayKey, withYear: Bool = false) -> String {
        let isOneYear = from.year == to.year, end = day(to, withYear: withYear || !isOneYear)
        if from == to { return end }
        guard isOneYear, from.month == to.month else { return day(from, withYear: !isOneYear) + " – " + end }
        return date("\(from.dayOfMonth)" + (HeraLanguage.isGerman ? ".–" : "–") + "\(to.dayOfMonth)", month(to.month), withYear ? to.year : nil)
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
