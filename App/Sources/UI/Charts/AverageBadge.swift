import SwiftUI
import HeraCore

extension View {
    /// The ground of a word or number inside a chart. Without it a line of the grid behind it would strike it through.
    func chartWord() -> some View {
        padding(.horizontal, 4)
            // A little lower than the line of text, so it leaves the halo of the point below it alone.
            .background { Capsule().fill(Palette.card.opacity(0.85)).padding(.vertical, 2) }
    }
}

/// "Ø 57" at the end of the dotted line, in the column of the axis numbers, so it never covers a point.
struct AverageBadge: View {
    /// nil where the number would take too much room.
    let text: String?
    let tint: Color

    var body: some View {
        Text(verbatim: "Ø" + (text.map { "\u{00A0}" + $0 } ?? ""))
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Palette.text)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(tint.opacity(0.18), in: .capsule)
            .background(Palette.card, in: .capsule)
            .accessibilityHidden(true)
    }
}
