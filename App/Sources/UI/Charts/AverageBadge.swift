import SwiftUI
import HeraCore

/// "Ø 57" at the end of the dotted line, in the column of the axis numbers, so it never covers a point.
struct AverageBadge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(verbatim: "Ø\u{00A0}" + text)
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
