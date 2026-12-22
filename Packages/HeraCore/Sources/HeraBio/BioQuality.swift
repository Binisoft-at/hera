import Foundation
import HeraBase

/// How much a value still says, 0…1, and the word for it. Values fade slowly, so a report that turns one year old
/// never moves the age overnight.
enum BioQuality {
    /// A measurement is fresh for three months.
    static let freshDays = 90
    /// Then it fades until it is gone after a year.
    static let lastDay = 365

    struct Rating: Equatable {
        var quality: Double
        var status: BioDataStatus

        static let missing = Rating(quality: 0, status: .missing)

        func scaled(by factor: Double) -> Rating { Rating(quality: quality * factor, status: status) }
    }

    /// Blood values by the age of the sample: full for 3 months, 80 % at 6, nothing after 12.
    static func lab(age days: Int) -> Rating {
        switch days {
        case ..<0: .missing
        case ...92: Rating(quality: 1, status: .upToDate)
        case ...183: Rating(quality: 1 - 0.2 * Double(days - 92) / 91, status: .stillGood)
        case ..<lastDay: Rating(quality: 0.8 * Double(lastDay - days) / 182, status: .refreshSuggested)
        default: .missing
        }
    }

    /// Daily values by the days with data in the 28-day window. Fewer than 5 say nothing.
    static func daily(days: Int) -> Rating {
        guard days >= 5 else { return .missing }
        return days >= 20 ? Rating(quality: 1, status: .upToDate) : Rating(quality: Double(days) / 20, status: .calibrating)
    }

    /// Waist, body fat, weight, grip: full for 90 days, then a straight line down to zero after a year.
    static func measured(age days: Int) -> Rating {
        guard days >= 0, days < lastDay else { return .missing }
        guard days > freshDays else { return Rating(quality: 1, status: .upToDate) }
        let quality = Double(lastDay - days) / Double(lastDay - freshDays)
        return Rating(quality: quality, status: days <= 183 ? .stillGood : .refreshSuggested)
    }

    /// VO₂max by the number of estimates in 90 days.
    static func fitness(estimates: Int, age days: Int?) -> Rating {
        guard estimates > 0, (0...freshDays).contains(days ?? 0) else { return .missing }
        return estimates >= 3 ? Rating(quality: 1, status: .upToDate) : Rating(quality: 0.6, status: .calibrating)
    }

    /// Blood pressure swings through the day, so one day of readings counts half.
    static func bloodPressure(readings: Int, days: Int, age: Int) -> Rating {
        guard readings > 0 else { return .missing }
        let fresh = measured(age: age)
        guard readings >= 3, days >= 2 else {
            return Rating(quality: fresh.quality * 0.5, status: fresh.status == .upToDate ? .calibrating : fresh.status)
        }
        return fresh
    }

    /// Answers are full for half a year, fall to 60 % after a year and stay there: habits rarely turn upside down.
    static func answer(age days: Int) -> Rating {
        switch days {
        case ..<0: .missing
        case ...180: Rating(quality: 1, status: .upToDate)
        case ..<lastDay: Rating(quality: 1 - 0.4 * Double(days - 180) / Double(lastDay - 180), status: .refreshSuggested)
        default: Rating(quality: 0.6, status: .refreshSuggested)
        }
    }

    static let permanent = Rating(quality: 1, status: .upToDate)
}
