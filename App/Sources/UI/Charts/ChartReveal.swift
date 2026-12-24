import SwiftUI

extension View {
    /// A chart opens from left to right, the way its time goes. Once per visit, not again on every scroll.
    func chartReveal() -> some View { modifier(ChartReveal()) }

    /// For what stands above the line: it follows when the line is there.
    func chartFollows() -> some View { modifier(ChartReveal(isWipe: false)) }
}

private struct ChartReveal: ViewModifier {
    var isWipe = true
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .mask(alignment: .leading) {
                // A little wider than the chart, so the halo at an edge isn't cut. Higher too, because the word above the highest day stands
                // outside of the plot.
                Rectangle().padding(.horizontal, -ChartSize.halo).padding(.vertical, -Space.section).scaleEffect(x: isOpen || reduceMotion || !isWipe ? 1 : 0, anchor: .leading)
            }
            .opacity(isOpen || (isWipe && !reduceMotion) ? 1 : 0)
            .onAppear {
                guard !isOpen else { return }
                withAnimation(isWipe && !reduceMotion ? .easeOut(duration: 0.7) : .easeOut(duration: 0.3).delay(reduceMotion ? 0 : 0.35)) { isOpen = true }
            }
    }
}
