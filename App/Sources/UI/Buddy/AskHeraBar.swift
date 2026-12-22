import SwiftUI
import HeraCore

/// "Frag Hera etwas …" with her face and a question that fits the page. On the iPhone it sits above the tab bar and folds into it
/// while scrolling; on the Mac it is a rounded bar at the bottom of the sidebar.
struct AskHeraBar: View {
    @Environment(AppModel.self) private var app
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif

    var body: some View {
        Button { app.open(.buddy(question: nil)) } label: { label }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Ask Hera something", "Frag Hera etwas"))
            .accessibilityValue(secondLine ?? "")
            .accessibilityHint(tr("Opens the chat", "Öffnet den Chat"))
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.frame(in: .global).minY } action: { top in AskBarSpot.shared.top = top }
    }

    @ViewBuilder private var label: some View {
        #if os(iOS)
        // The bar has a fixed height, so very large text stops growing here. The chat itself grows with it.
        content
            .padding(.horizontal, isShort ? 10 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        #else
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Palette.raised, in: .rect(cornerRadius: 22, style: .continuous))
            .contentShape(.rect(cornerRadius: 22))
        #endif
    }

    private var content: some View {
        HStack(spacing: isShort ? 7 : 10) {
            BuddyFigure(mood: app.buddy.mood, size: isShort ? 26 : 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(firstLine).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                if !isShort, let secondLine {
                    Text(secondLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        return app.buddy.suggestions(app.buddy.screen).first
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
