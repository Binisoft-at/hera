import SwiftUI
import HeraCore

/// The chat before the first question: Hera says hello, tells what matters now, and shows what can be asked.
struct ChatGreeting: View {
    let onAsk: (String) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: Space.large) {
            VStack(spacing: Space.medium) {
                BuddyFace(mood: app.buddy.mood, size: 96)
                VStack(spacing: 4) {
                    Text(title).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Ask me about your day, your numbers or your plan.", "Frag mich nach deinem Tag, deinen Werten oder deinem Plan."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.center)
            }
            .padding(.top, Space.large)
            .accessibilityElement(children: .combine)
            if let briefing = app.buddy.briefing {
                ChatBriefing(briefing: briefing)
                questions
            } else if isReading {
                reading
            } else {
                nothingYet
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var title: String { app.buddy.briefing?.title ?? tr("Hi, I'm Hera", "Hallo, ich bin Hera") }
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
            .frame(minHeight: 50)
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
                ForEach(Array(briefing.lines.enumerated()), id: \.offset) { _, line in row(line) }
                if let action = briefing.action {
                    Button(action.title) { app.buddy.perform(action) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(Palette.accent)
                }
            }
        }
    }

    private func row(_ line: BuddyLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: line.symbol)
                .foregroundStyle(Palette.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(line.text)
                .foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }
}
