import SwiftUI
import HeraCore

/// "Woher das kommt": who put an answer into words, and which values it rests on, as they were then.
struct ChatSourceView: View {
    let message: ChatMessage

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraPage(spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.medium) {
                author
                if message.brain == .cloud { sent }
            }
            .padding(.top, Space.small)
            values
        }
        .navigationTitle(tr("Where this comes from", "Woher das kommt"))
        .inlineNavigationTitle()
    }

    private var brain: BrainKind { message.brain ?? .templates }

    private var author: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: brain.symbol, tint: Palette.label, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.author).font(.headline).foregroundStyle(Palette.text)
                        Text(time).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                Text(explanation).font(.subheadline).foregroundStyle(Palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var time: String {
        let day = HeraFormat.relativeDay(DayKey(message.date), today: DayKey(Date()))
        return "\(day), \(ClockTime(message.date).text)"
    }

    private var explanation: String {
        switch brain {
        case .templates:
            tr("A fixed, checked text of this app. No language model was involved. Hera only puts your values into it.",
               "Ein fester, geprüfter Text dieser App. Kein Sprachmodell war beteiligt. Hera setzt nur deine Werte ein.")
        case .onDevice:
            tr("A language model put this into words. It ran on this device, and nothing left it. Hera compared the numbers with your values, but the assessment can still be wrong.",
               "Ein Sprachmodell hat das formuliert. Es lief auf diesem Gerät, und nichts hat es verlassen. Hera hat die Zahlen mit deinen Werten verglichen, die Einordnung kann trotzdem falsch sein.")
        case .cloud:
            tr("A language model by Anthropic put this into words. Your question and what it needed went there. Hera compared the numbers with your values, but the assessment can still be wrong.",
               "Ein Sprachmodell von Anthropic hat das formuliert. Deine Frage und was dafür nötig war, gingen dorthin. Hera hat die Zahlen mit deinen Werten verglichen, die Einordnung kann trotzdem falsch sein.")
        }
    }

    private var sent: some View {
        HeraCard(padding: 0) {
            NavigationLink { SentDataView() } label: {
                row(tr("What Claude gets", "Was Claude bekommt"), "eye", opens: true) { EmptyView() }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Values

    @ViewBuilder private var values: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("The values in it", "Die Werte darin"), detail: message.facts.isEmpty ? nil : tr("As they were when you asked.", "So, wie sie bei deiner Frage waren."))
            if message.facts.isEmpty {
                HeraCard {
                    Text(tr("This answer names none of your values.", "In dieser Antwort kommt keiner deiner Werte vor."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                }
            } else {
                HeraCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(message.facts) { fact in
                            if fact.id != message.facts.first?.id { Hairline().padding(.leading, 60) }
                            value(fact)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func value(_ fact: BuddyFact) -> some View {
        if let metric = fact.metric {
            // Not with a value: the chat opened this page with a destination of its own, and the next one would lie below it.
            NavigationLink { PlacePage(place: .metric(metric)).sheetTitleColour() } label: { line(fact, opens: true) }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Opens the page of this value", "Öffnet die Seite dieses Werts"))
        } else {
            line(fact, opens: false)
        }
    }

    private func line(_ fact: BuddyFact, opens: Bool) -> some View {
        row(fact.label.text, fact.metric?.symbol ?? "number", tint: fact.metric?.tint ?? Palette.label, note: fact.comparisonText, opens: opens) {
            Text(fact.valueText).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    private func row(_ title: String, _ symbol: String, tint: Color = Palette.accent, note: String? = nil, opens: Bool, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Palette.text)
                if let note { Text(note).font(.footnote).foregroundStyle(Palette.label).monospacedDigit() }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            end()
            if opens { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true) }
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.small)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
