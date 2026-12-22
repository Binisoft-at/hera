import SwiftUI
import Accessibility
import HeraCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

extension View {
    /// Little messages from Hera that slide in above the tab bar. She decides when (`OverlayPolicy`); this only shows them.
    func buddyOverlay() -> some View { modifier(BuddyOverlay()) }
}

private struct BuddyOverlay: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Lower edge of the page in the window.
    @State private var bottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.frame(in: .global).maxY } action: { edge in bottom = edge }
            // She never slides in while the person is typing, on no page of the app.
            .onReceive(NotificationCenter.default.publisher(for: Self.typingBegins)) { _ in app.buddy.isInputOpen = true }
            .onReceive(NotificationCenter.default.publisher(for: Self.typingEnds)) { _ in app.buddy.isInputOpen = false }
            .overlay(alignment: alignment) {
                if let message = app.buddy.bubble {
                    BuddyBubble(message: message)
                        .frame(maxWidth: maxWidth)
                        .padding(.horizontal, Space.medium)
                        .padding(.bottom, distance)
                        .transition(entrance)
                        .id(message.id)
                }
            }
    }

    #if os(iOS)
    private static let typingBegins = UIResponder.keyboardWillShowNotification
    private static let typingEnds = UIResponder.keyboardWillHideNotification
    #else
    private static let typingBegins = NSText.didBeginEditingNotification
    private static let typingEnds = NSText.didEndEditingNotification
    #endif

    private var entrance: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity) }

    #if os(macOS)
    private var alignment: Alignment { .bottomTrailing }
    private var maxWidth: CGFloat { 400 }
    private var distance: CGFloat { Space.large }
    #else
    private var alignment: Alignment { .bottom }
    private var maxWidth: CGFloat { 520 }

    /// Just above the bar. While its place isn't known, high enough for the bar and the tab bar together.
    private var distance: CGFloat {
        guard let top = AskBarSpot.shared.top else { return 118 }
        let gap = bottom - top
        return gap > 0 && gap < 260 ? gap + Space.small : 118
    }
    #endif
}

private struct BuddyBubble: View {
    let message: BuddyMessage

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var pull: CGFloat = 0
    @State private var showsAll = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            BuddyFigure(mood: buddyMood(message: message), size: 42)
            VStack(alignment: .leading, spacing: 3) {
                texts
                if let action { button(action) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            closeButton
        }
        .padding(.leading, 14)
        .padding(.vertical, 12)
        .padding(.trailing, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .offset(y: pull)
        .opacity(pull > 0 ? max(0.4, 1 - pull / 240) : 1)
        .gesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { app.buddy.closeBubble() }
        .task { await stayForAWhile() }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(message.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Text(message.body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(showsAll ? nil : 5)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
        .contentShape(.rect)
        .onTapGesture { withAnimation(.snappy) { showsAll = true } }
        .accessibilityElement(children: .combine)
    }

    private var action: BuddyAction? { message.action ?? message.lines.compactMap(\.action).first }

    private func button(_ action: BuddyAction) -> some View {
        Button { app.buddy.perform(action) } label: {
            Text(action.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var closeButton: some View {
        Button { app.buddy.closeBubble() } label: {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Close", "Schließen"))
        .padding(.top, -8)
    }

    /// Down puts it away. Up only gives a little, like a rubber band.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let height = value.translation.height
                pull = height > 0 ? height : height / 8
            }
            .onEnded { value in
                if value.predictedEndTranslation.height > 70 {
                    app.buddy.closeBubble()
                } else {
                    withAnimation(reduceMotion ? nil : .snappy) { pull = 0 }
                }
            }
    }

    /// Long enough to read it calmly. With VoiceOver it stays until it is closed.
    private func stayForAWhile() async {
        if isVoiceOverOn {
            // A moment later, so it doesn't cut off what is being read right now.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let spoken = "Hera: \(message.title). \(message.body)"
            AccessibilityNotification.Announcement(spoken).post()
            return
        }
        let seconds = min(30, 9 + Double(message.title.count + message.body.count) / 14)
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled else { return }
        app.buddy.closeBubble(byPerson: false)
    }
}
