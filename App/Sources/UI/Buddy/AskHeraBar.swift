import SwiftUI
import HeraCore

/// "Frag Hera etwas …" and a question that fits the page: the one way to her that is always there, also when she is quiet otherwise. A
/// plain symbol and not her face, because she already stands on many pages. On the iPhone the bar sits above the tab bar and folds into it
/// while scrolling; on the Mac it is a rounded bar at the bottom of the sidebar.
struct AskHeraBar: View {
    @Environment(AppModel.self) private var app
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif

    var body: some View {
        Button { app.open(.buddy(question: nil)) } label: { label }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Talk to Hera", "Mit Hera sprechen"))
            // What stands there also works with Voice Control.
            .accessibilityInputLabels([tr("Ask Hera", "Frag Hera"), tr("Talk to Hera", "Mit Hera sprechen")])
            .accessibilityValue(secondLine ?? "")
            .accessibilityHint(tr("Opens the chat", "Öffnet den Chat"))
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.frame(in: .global).minY } action: { top in AskBarSpot.shared.top = top }
    }

    @ViewBuilder private var label: some View {
        #if os(iOS)
        // The bar has a fixed height, so very large text stops growing here. The chat itself grows with it.
        content
            .padding(.horizontal, isShort ? Space.medium : Space.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            // The system's glass lets large words of the page stand behind these two lines. The veil keeps them readable and the glass visible.
            .background(Palette.card.opacity(0.6), in: .capsule)
            .contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        #else
        content
            .padding(.horizontal, Space.medium)
            .padding(.vertical, Space.small)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Palette.raised, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .contentShape(.rect(cornerRadius: Space.smallCorner))
        #endif
    }

    private var content: some View {
        HStack(spacing: isShort ? Space.small : Space.medium) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font((isShort ? Font.body : Font.title3).weight(.medium))
                .foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(firstLine).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                if !isShort, let secondLine {
                    Text(secondLine)
                        .font(.caption)
                        .foregroundStyle(Palette.label)
                        .lineLimit(Self.questionLines)
                        .id(secondLine)
                        .transition(.opacity)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .animation(.snappy, value: secondLine)
        .animation(.snappy, value: isShort)
    }

    /// The sidebar of the Mac is narrower than an iPhone, but it has room upwards.
    #if os(macOS)
    private static let questionLines = 2
    #else
    private static let questionLines = 1
    #endif

    /// Next to the tabs there is only room for a few words.
    private var isShort: Bool {
        #if os(iOS)
        if case .inline? = placement { return true }
        #endif
        return false
    }

    private var firstLine: String {
        if isShort { return app.buddy.isWorking ? tr("One moment …", "Moment …") : tr("Ask Hera …", "Frag Hera …") }
        return tr("Ask Hera something …", "Frag Hera etwas …")
    }

    private var secondLine: String? {
        if app.buddy.isWorking { return tr("Hera is answering …", "Hera antwortet …") }
        // A question she suggests is a remark, too.
        return app.buddy.presence.speaksUnasked ? app.buddy.suggestions(app.buddy.screen).first : nil
    }
}

/// Where the bar is on the screen, so a message from Hera can sit right above it. The bar moves when the tab bar folds, and the
/// system doesn't tell anybody how high it is.
@MainActor
@Observable
final class AskBarSpot {
    static let shared = AskBarSpot()
    /// The upper edge in the window. nil until the bar has been on the screen.
    var top: CGFloat?
}
