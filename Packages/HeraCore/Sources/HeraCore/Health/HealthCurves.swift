import Foundation
import HeraBase

/// Straight lines between points, flat outside. What a value is worth, 0…100. The guide names the studies; where none sets a line, it says so.
struct HealthCurve: Sendable {
    let points: [(x: Double, y: Double)]

    init(_ points: (x: Double, y: Double)...) { self.points = points }

    func callAsFunction(_ x: Double) -> Double { Stats.interpolate(x, points) ?? 0 }
}

extension HealthCurve {
    /// Percentile for age and sex. Mandsager 2018: no upper limit of the benefit.
    static let vo2 = HealthCurve((1, 5), (5, 20), (25, 42), (50, 62), (75, 80), (90, 92), (97.5, 100))
    /// Beats per minute. Zhang 2016.
    static let restingRate = HealthCurve((48, 100), (55, 90), (60, 78), (65, 66), (70, 54), (80, 32), (90, 12), (100, 0))
    /// Minutes a week, hard ones twice. The bands of Life's Essential 8 and WHO's 150 to 300 minutes.
    static let cardio = HealthCurve((0, 10), (30, 35), (60, 52), (90, 65), (150, 82), (300, 100))
    /// Minutes a week. Momma 2022: most of the benefit at 30 to 60 minutes.
    static let strength = HealthCurve((0, 20), (20, 50), (40, 74), (60, 90), (90, 100))
    /// Steps a day under 60 and from 60 on. Paluch 2022.
    static let steps = HealthCurve((1_500, 10), (3_500, 35), (5_500, 58), (7_500, 78), (10_000, 100))
    static let steps60 = HealthCurve((1_500, 15), (3_000, 42), (4_500, 64), (6_000, 84), (8_000, 100))
    /// Own choice: Recovery compares with the person, and 60 is an ordinary mean.
    static let recovery = HealthCurve((20, 10), (30, 24), (45, 54), (60, 78), (72, 94), (85, 100))
    /// Waist ÷ height. "Keep your waist under half your height" (NICE).
    static let waist = HealthCurve((0.49, 100), (0.50, 95), (0.55, 62), (0.60, 36), (0.70, 8))
    /// Life's Essential 8, with the low side. A plateau: nothing between 20 and 25 is better than anything else there.
    static let bmi = HealthCurve((16, 30), (18.5, 80), (20, 100), (25, 100), (27.5, 76), (30, 48), (35, 20), (40, 4))
    /// mmHg, mmol/L and percent. Life's Essential 8; there it is non-HDL instead of LDL.
    static let systolic = HealthCurve((118, 100), (125, 78), (135, 50), (150, 24), (170, 0))
    static let diastolic = HealthCurve((76, 100), (82, 78), (88, 50), (95, 24), (105, 0))
    static let ldl = HealthCurve((2.6, 100), (3.4, 72), (4.1, 46), (4.9, 22), (6.0, 5))
    static let hba1c = HealthCurve((5.5, 100), (5.7, 88), (6.4, 52), (7.0, 34), (8.0, 20), (10.0, 0))
    /// Per day. The first cigarette costs the most.
    static let cigarettes = HealthCurve((0, 100), (1, 45), (5, 22), (15, 6), (25, 0))
    /// Years since the last one. The steps of Life's Essential 8, smoothed.
    static let quit = HealthCurve((0, 30), (1, 55), (5, 80), (15, 100))
    /// Grams a week. Canada's guidance: two drinks (27 g) low, six (81 g) moderate.
    static let alcohol = HealthCurve((0, 100), (27, 90), (81, 70), (150, 45), (300, 15), (450, 0))
    /// Own choice around the bands of Hera's Stress.
    static let stress = HealthCurve((10, 100), (18, 90), (25, 76), (35, 54), (50, 28), (70, 4))
    /// Minutes a day. Burns 2023 shows the direction, not the size.
    static let daylight = HealthCurve((0, 25), (20, 52), (45, 74), (90, 94), (120, 100))
    /// Days a week with friends or family. Holt-Lunstad 2010.
    static let people = HealthCurve((0, 30), (1, 55), (2, 72), (3, 85), (5, 100))
    /// Minutes a week. Ten minutes a day already work. Practising nothing is no bad state, so these don't begin at 0.
    static let quiet = HealthCurve((0, 45), (15, 62), (35, 78), (70, 94), (120, 100))
    /// Days a week.
    static let gratitude = HealthCurve((0, 45), (1, 64), (2, 78), (3, 88), (5, 100))
    /// Days a week. White 2019: 120 minutes a week.
    static let nature = HealthCurve((0, 40), (1, 68), (2, 88), (3, 100))
    /// An answer in five steps.
    static let fiveSteps = HealthCurve((1, 0), (5, 100))
}
