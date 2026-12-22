import SwiftUI
import HeraCore

/// The chat before the first question: Hera says hello, tells what matters now, and shows what can be asked.
struct ChatGreeting: View {
    /// While the person types, she listens and is small, so the keyboard doesn't push everything away.
    let isTyping: Bool
    let onAsk: (String) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Space.large) {
            hello
            if let briefing = app.buddy.greeting {
                ChatBriefing(briefing: briefing)
                questions
            } else if isReading {
                reading
            } else {
                nothingYet
            }
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .smooth(duration: Motion.standard), value: isSmall)
    }

    private var hello: some View {
        let layout = isSmall ? AnyLayout(HStackLayout(alignment: .center, spacing: Space.medium)) : AnyLayout(VStackLayout(alignment: .center, spacing: Space.small))
        return layout {
            BuddyFigure(mood: mood, size: isSmall ? 48 : typeSize.isAccessibilitySize ? 80 : 112)
            VStack(spacing: 4) {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                if !isSmall {
                    Text(tr("Ask me about your day, your numbers or your plan.", "Frag mich nach deinem Tag, deinen Werten oder deinem Plan."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.label)
                }
            }
            .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// On a Mac the field always has the cursor, and no keyboard takes any room.
    private var isSmall: Bool {
        #if os(macOS)
        false
        #else
        isTyping
        #endif
    }

    private var mood: BuddyMood {
        if isSmall { return .listening }
        guard app.buddy.greeting == nil else { return app.buddy.mood }
        return isReading ? .thinking : .uncertain
    }

    private var title: String { app.buddy.greeting?.title ?? tr("Hi, I'm Hera", "Hallo, ich bin Hera") }
    private var isReading: Bool { app.health.phase == .starting || app.health.isCalculating }

    @ViewBuilder private var questions: some View {
        let suggestions = app.buddy.suggestions(app.buddy.screen)
        if !suggestions.isEmpty {
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(suggestions, id: \.self) { question in
                        if question != suggestions.first { Hairline().padding(.leading, Space.large) }
                        row(question)
                    }
                }
            }
        }
    }

    private func row(_ question: String) -> some View {
        Button { onAsk(question) } label: {
            HStack(spacing: Space.medium) {
                Text(question).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "arrow.up").font(.footnote.weight(.semibold)).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            .padding(.horizontal, Space.large)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Asks this question", "Stellt diese Frage"))
    }

    private var reading: some View {
        HeraCard {
            HStack(spacing: Space.medium) {
                ProgressView().controlSize(.small)
                Text(tr("I'm still reading your data. Ask me in a moment.", "Ich lese deine Daten noch. Frag mich gleich."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
            }
        }
    }

    private var nothingYet: some View {
        HeraCard {
            #if os(macOS)
            EmptyHint(symbol: "laptopcomputer.and.iphone", title: tr("Nothing here yet", "Noch nichts da"),
                      message: tr("Your Mac gets its numbers from Hera on your iPhone. Connect the two in Settings.",
                                  "Dein Mac bekommt seine Werte von Hera auf deinem iPhone. Verbinde beide in den Einstellungen."),
                      actionTitle: tr("Open Settings", "Einstellungen öffnen")) { app.open(.settings) }
            #else
            EmptyHint(symbol: "heart.text.square", title: tr("I don't know your day yet", "Ich kenne deinen Tag noch nicht"),
                      message: tr("Let me read Apple Health, then I can answer from your own numbers.",
                                  "Lass mich Apple Health lesen, dann antworte ich mit deinen eigenen Werten."),
                      actionTitle: tr("Connect Apple Health", "Apple Health verbinden")) { app.open(.welcome) }
            #endif
        }
    }
}

/// Today in a few lines. A line can bring its own button.
private struct ChatBriefing: View {
    let briefing: BuddyMessage

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                BuddySentences(sentences: briefing.sentences)
                if let action = briefing.action {
                    Button(action.title) { app.buddy.perform(action) }.buttonStyle(.hera)
                }
            }
        }
    }
}
