import SwiftUI
import HeraCore

/// One of her sentences with the symbol of its topic.
struct BuddySentence: Identifiable {
    let id: Int
    let symbol: String
    let text: String
}

extension BuddyMessage {
    var sentences: [BuddySentence] { lines.enumerated().map { BuddySentence(id: $0.offset, symbol: $0.element.symbol, text: $0.element.text) } }
}

extension String {
    /// "7h 45m" and "52–71 %" stay on one line. Only for showing: her texts are also compared, copied and checked, always with a normal space.
    var unbrokenDurations: String { replacingOccurrences(of: #"(\d)h (\d)"#, with: "$1h\u{00A0}$2", options: .regularExpression).keepingRanges }
}

/// Her sentences, one below the other.
struct BuddySentences: View {
    let sentences: [BuddySentence]

    var body: some View {
        ForEach(sentences) { sentence in
            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                Image(systemName: sentence.symbol).foregroundStyle(Palette.label).frame(width: 24).accessibilityHidden(true)
                Text(sentence.text.unbrokenDurations).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }
}

extension View {
    /// The quiet surface under everything that comes from Hera herself. While one is on the screen, her little message doesn't bring a
    /// second figure along (`BuddyCenter.standsOnPage`).
    func buddySurface() -> some View { modifier(BuddySurface()) }

    /// The same for a figure of her that stands without that surface, for example on an empty page.
    func buddyStandsHere() -> some View { modifier(BuddyStandsHere()) }
}

private struct BuddyStandsHere: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content.onAppear { app?.buddy.steppedOnPage(id) }.onDisappear { app?.buddy.leftPage(id) }
    }
}

private struct BuddySurface: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.subtle, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .onAppear { app.buddy.steppedOnPage(id) }
            .onDisappear { app.buddy.leftPage(id) }
    }
}

/// One line from Hera about the page. Tap it for the summary and questions. She is small next to it; with "Visible" in the buddy settings
/// she stands there as a figure.
struct BuddyNote: View {
    let screen: BuddyScreen

    @Environment(AppModel.self) private var app
    @Environment(\.buddyPresence) private var presence
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isOpen = false

    var body: some View {
        if let hint = app.buddy.hint(screen) {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                    head(hint).padding(Space.large).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? tr("Hides the summary", "Blendet die Zusammenfassung aus")
                                   : tr("Shows a summary of this page", "Zeigt eine Zusammenfassung dieser Seite"))
                // Outside the button, because it has buttons of its own.
                if isOpen {
                    VStack(alignment: .leading, spacing: Space.medium) { details(without: hint.lines.first?.text) }
                        .padding([.horizontal, .bottom], Space.large)
                        .transition(.opacity)
                }
            }
            .buddySurface()
            .sensoryFeedback(.selection, trigger: isOpen)
        }
    }

    @ViewBuilder private func head(_ hint: BuddyMessage) -> some View {
        let mood = buddyMood(message: hint), text = hint.lines.first?.text
        if presence == .full {
            BuddyCard(mood: mood, title: hint.title, text: text, isOpen: isOpen)
        } else {
            // With very large text she stands above the words, which need the whole width.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.small))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Space.medium))
            layout {
                BuddyFigure(mood: mood, size: 48)
                HStack(spacing: Space.medium) {
                    Text(text ?? hint.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.label)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// The summary, without the sentence that already stands at the top.
    @ViewBuilder private func details(without shown: String?) -> some View {
        if let summary = app.buddy.summary(screen) {
            BuddySentences(sentences: summary.sentences.filter { $0.text != shown })
            if let action = summary.action {
                Button(action.title) { app.buddy.perform(action) }.buttonStyle(.hera)
            }
        }
        ForEach(app.buddy.suggestions(screen), id: \.self) { question in
            Button { app.open(.buddy(question: question)) } label: {
                Label(question, systemImage: "bubble.left").font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}
