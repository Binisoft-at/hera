import SwiftUI
import HeraCore

/// Marks in charts: lines, areas, capsules. Never text.
enum ChartInk {
    static let sleep = Color(light: 0x5A49C9, dark: 0x8A7CF0)
    static let move = Color(light: 0xD43F27, dark: 0xF0573F)
    static let calm = Color(light: 0x1E9A62, dark: 0x3CC98A)
    static let energy = Color(light: 0xCC8500, dark: 0xF3B63C)
    static let stress = Color(light: 0x0E7AA3, dark: 0x3BA3BD)
    /// Ordinary time where the topic has no colour of its own: Strain and heart rate.
    static let rest = Palette.control

    static func phase(_ kind: DayRibbon.Phase.Kind) -> Color {
        switch kind {
        case .sleep, .nap: sleep
        case .workout, .active: move
        case .mindful: calm
        case .tense: stress
        }
    }

    static func base(_ topic: DayRibbon.Topic) -> Color {
        switch topic {
        case .energy: energy
        case .stress: stress
        case .strain, .heart: rest
        case .caffeine: ScoreKind.nutrition.gradient[1]
        }
    }

    /// The dot of now. A grey line needs a stronger one.
    static func now(_ topic: DayRibbon.Topic) -> Color {
        switch topic {
        case .strain: move
        case .heart: Palette.text
        default: base(topic)
        }
    }

    /// A symbol on a capsule in its own colour: 3 : 1 there.
    static func symbol(_ kind: DayRibbon.Phase.Kind) -> Color { phase(kind).mix(with: Palette.text, by: 0.2) }

    /// The line of a trend.
    static func trend(_ metric: MetricID) -> Color {
        switch metric {
        case .energy: energy
        case .stress, .sleepStress, .daytimeStress: stress
        // The only two without a colour of their own. Body, Mind and Soul have one.
        case .healthScore, .biologicalAge: Palette.text
        default: metric.gradient[1]
        }
    }
}

/// How large things are in a chart, in points.
enum ChartSize {
    static let line: CGFloat = 3
    static let thinLine: CGFloat = 2.4
    /// Free space between two strokes.
    static let air: CGFloat = 2
    /// Radii of the dot of now.
    static let dot: CGFloat = 4, ring: CGFloat = 5.5, halo: CGFloat = 9
    /// Radii of the point under the finger.
    static let touched: CGFloat = 5.5, touchedRing: CGFloat = 7.5
    static let lane: CGFloat = 22, laneCompact: CGFloat = 16, laneWatch: CGFloat = 14
    static let plot: CGFloat = 150, plotWide: CGFloat = 200, plotCompact: CGFloat = 44
    static let trend: CGFloat = 170, trendWide: CGFloat = 230
    /// From here on a chart has room for more height and more hours.
    static let wide: CGFloat = 560
    static let header: CGFloat = 44
    static let hours: CGFloat = 17
    static let axisColumn: CGFloat = 30
    static let bubbleCorner: CGFloat = 12
    static let bar: CGFloat = 6
    static let grid: CGFloat = 0.75
}
