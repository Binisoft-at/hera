import SwiftUI
import HeraCore

/// Hera's card: she stands on the left with one hand towards the words, next to a short heading and one or two sentences. Below them there
/// is room for more, for example the other sentences and at most two buttons.
///
/// Rules (docs/DESIGN.md): only one figure of her can be seen on a page, the card has no fixed height, and with very large text she
/// steps above the words. With "Quiet" she isn't there and the words take the whole width.
struct BuddyCard<Below: View>: View {
    var mood: BuddyMood = .idle
    let title: String
    var text: String?
    /// What the words are based on, for example "From sleep and recovery · today".
    var source: String?
    /// nil: 80 points, and 96 when the person wants to see more of her.
    var figureHeight: CGFloat?
    /// A chevron at the end. nil for a card that doesn't open.
    var isOpen: Bool?
    @ViewBuilder var below: Below

    @Environment(\.buddyPresence) private var presence
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            layout {
                BuddyFigure(mood: mood, size: height, style: .figure)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Text(title).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        if let isOpen {
                            Image(systemName: "chevron.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.label)
                                .rotationEffect(.degrees(isOpen ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                    }
                    if let text { Text(text).font(.subheadline).foregroundStyle(Palette.body) }
                    if let source { Text(source).font(.caption).foregroundStyle(Palette.label) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            below
        }
    }

    private var isLarge: Bool { typeSize.isAccessibilitySize }
    private var height: CGFloat { isLarge ? 56 : figureHeight ?? (presence == .full ? 96 : 80) }

    private var layout: AnyLayout {
        isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.small)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.medium))
    }
}

extension BuddyCard where Below == EmptyView {
    init(mood: BuddyMood = .idle, title: String, text: String? = nil, source: String? = nil, figureHeight: CGFloat? = nil, isOpen: Bool? = nil) {
        self.init(mood: mood, title: title, text: text, source: source, figureHeight: figureHeight, isOpen: isOpen) { EmptyView() }
    }
}
