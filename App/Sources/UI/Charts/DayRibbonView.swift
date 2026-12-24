import SwiftUI
import HeraCore

/// A day as a line with its phases, to read with the finger.
struct DayRibbonView: View {
    let ribbon: DayRibbon
    let facts: [Stat]
    var target: ClosedRange<Double>?
    /// `AppModel.workoutName` by workout.
    var names: [UUID: String] = [:]
    /// Formats the value.
    let unit: MetricID

    var body: some View { RibbonCanvas(ribbon: ribbon, target: target).frame(height: 150) }
}
