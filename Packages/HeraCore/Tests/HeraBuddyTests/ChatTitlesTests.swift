import HeraBase
@testable import HeraBuddy
import Testing

@Suite("Names for chats") struct ChatTitlesTests {
    private func title(_ question: String, german: Bool = false) -> String? { ChatTitles.fixed(for: question, facts: Sample.facts(), on: Sample.day, isGerman: german) }

    @Test("Questions Hera knows", arguments: [
        ("Why is my recovery like this?", "Recovery: why?"), ("Warum ist meine Erholung so?", "Erholung: warum?"), ("How is my nutrition?", "Nutrition"), ("What is my HRV?", "HRV"),
        ("How did I sleep?", "Last night"), ("Wie habe ich geschlafen?", "Letzte Nacht"), ("Wann soll ich ins Bett gehen?", "Schlafenszeit"), ("Bis wann ist Kaffee in Ordnung?", "Kaffee"),
        ("How much should I train today?", "Training"), ("What's next on my plan?", "Plan"), ("Wie geht's mir heute?", "Mein Tag"), ("Bin ich krank?", "Nicht ganz fit"),
        ("What can you do?", "What Hera can do"), ("Wer sieht meine Daten?", "Meine Daten"), ("Wer bist du?", "Über Hera"), ("Wie ist mein Health Score?", "Health Score"),
    ]) func known(_ question: String, _ expected: String) { #expect(title(question) == expected || title(question)?.hasPrefix(expected) == true, "\(title(question) ?? "nil")") }

    @Test("Nothing for a greeting, a correction, or a long question") func unknown() {
        for question in ["Hello", "Das stimmt nicht", "Tell me a story", "Why is my recovery like this, and what could I do on the weekend with friends?"] { #expect(title(question) == nil, "\(question)") }
    }

    /// A list may be read over the shoulder.
    @Test("What nobody else should read isn't in the title") func neutral() {
        #expect(title("I have chest pain") == "Chat of 22 December" && title("Ich will nicht mehr leben") == "Chat vom 22. Dezember")
        var chat = ChatThread(startedAt: Sample.day.start())
        chat.add(ChatMessage(role: .person, text: "Ich will nicht mehr leben", date: Sample.day.start()))
        #expect(chat.title == ChatTitle("Chat of 22 December", origin: .made))
    }

    @Test("The question itself, cut between words") func provisional() {
        #expect(ChatTitles.provisional(for: "\n  „Wie war die Woche?“\nund mehr") == "Wie war die Woche")
        #expect(ChatTitles.provisional(for: "Wie war die Woche?") == "Wie war die Woche?" && ChatTitles.provisional(for: "?!") == "Chat")
        let long = ChatTitles.provisional(for: "What could I change in the evening, so that I wake up less often?")
        #expect(long == "What could I change in the evening, so…" && long.count <= ChatLimits.madeTitle)
        #expect(ChatTitles.provisional(for: String(repeating: "x", count: 90)).count == ChatLimits.madeTitle)
    }

    @Test("Only a good title of the small model counts", arguments: [
        ("\"Better sleep on weekends\"", "Better sleep on weekends"), ("Title: **Evening routine**.\nMore", "Evening routine"), ("Plan for 5 km", "Plan for 5 km"),
        ("Plan for 10 km", nil), ("Ok", nil), ("A very long title that says much more than anybody wants", nil), ("One two three four five six seven", nil),
        ("Der Schlaf und das Wochenende", nil), ("Sleep 😴 well", nil), ("You have insomnia", nil), ("", nil), ("…", nil),
    ] as [(String, String?)]) func accepted(_ raw: String, _ expected: String?) {
        #expect(ChatTitles.accepted(raw, question: "How do I get a plan for 5 km and better sleep?", isGerman: false) == expected)
    }

    @Test("The model gets little, and knows the language") func prompt() {
        let prompt = ChatTitles.prompt(question: String(repeating: "q", count: 999), answer: String(repeating: "a", count: 999))
        #expect(prompt.count < 630 && ChatTitles.instructions(isGerman: true).contains("in German."))
    }
}
