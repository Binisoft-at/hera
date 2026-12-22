import SwiftUI

/// The two buttons of the app (docs/DESIGN.md): one main button filled with the accent colour, and a quiet one for everything else.
/// Corners of 16, at least 44 points high, and the words wrap instead of being cut when the text is large.
///
/// The quiet one looks like the bordered button of the system, but it can be read on every surface. The system mixes its tint with whatever
/// is behind it, and on Hera's own card that would be too weak (4.4 : 1).
struct HeraButtonStyle: ButtonStyle {
    var isMain = false
    /// As wide as the place it stands in.
    var isWide = false
    /// Another colour only where the button takes something away.
    var tint = Palette.accent

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(ink)
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: height)
            .background(fill, in: shape)
            .background(Palette.card, in: shape)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: Motion.fast), value: configuration.isPressed)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Space.smallCorner, style: .continuous) }

    private var ink: Color {
        guard isEnabled else { return Palette.label }
        return isMain ? Palette.onAccent : tint
    }

    private var fill: Color {
        guard isEnabled else { return Palette.raised }
        return isMain ? tint : tint.opacity(0.12)
    }

    #if os(macOS)
    private var height: CGFloat { controlSize == .large ? 36 : 30 }
    #else
    private var height: CGFloat { controlSize == .large ? 50 : 44 }
    #endif
}

extension ButtonStyle where Self == HeraButtonStyle {
    static var hera: HeraButtonStyle { HeraButtonStyle() }
    static var heraDelete: HeraButtonStyle { HeraButtonStyle(tint: Palette.danger) }
    /// At most one on a page.
    static var heraMain: HeraButtonStyle { HeraButtonStyle(isMain: true) }
}
