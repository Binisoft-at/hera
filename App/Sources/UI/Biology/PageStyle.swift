import SwiftUI

// Two things every page of Biology and the lab values shares.

extension View {
    /// For a `ChipRow` of a page: it scrolls under the edges of the screen, and its first chip stands exactly above the cards.
    func toScreenEdge() -> some View {
        contentMargins(.horizontal, Space.page - Space.large, for: .scrollContent)
            .padding(.horizontal, -Space.page)
    }

    /// With Reduce Motion everything on the page changes at once: folding, sorting, counting numbers and scrolling to a place.
    func respectsReduceMotion() -> some View { modifier(ReducedMotion()) }
}

private struct ReducedMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { change in
            guard reduceMotion else { return }
            change.animation = nil
            // Also for the animations that a view inside brings itself.
            change.disablesAnimations = true
        }
    }
}
