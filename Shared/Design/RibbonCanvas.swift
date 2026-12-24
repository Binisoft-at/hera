import SwiftUI
import HeraCore

/// The drawing of a day, for the app and the watch.
struct RibbonCanvas: View, Equatable {
    enum Style { case full, compact, watch }

    let ribbon: DayRibbon
    var style: Style = .full
    /// Today's target zone, only for strain.
    var target: ClosedRange<Double>?
    /// While the finger reads a value, the dot of now is gone.
    var dimmed = false

    var body: some View { RoundedRectangle(cornerRadius: Space.small).fill(Palette.track) }
}
