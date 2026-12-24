import Foundation
import HeraBase
import HeraBuddy

/// Made-up chats for the demo and the tour, in the app's language. Nothing in them names a value, so they fit every demo day.
public enum DemoChats {
    /// The chat `buddy:old` shows.
    public static let pinned = id(3)

    public static func all(now: Date, timeZone: TimeZone = .current) -> [ChatThread] {
        let today = DayKey(now, timeZone: timeZone), recent = now.addingTimeInterval(-3 * 3_600)
        func at(_ hour: Int, _ minute: Int, daysAgo: Int) -> Date { ClockTime(minutes: hour * 60 + minute).date(on: today - daysAgo, timeZone: timeZone) }
        // Early in the day three hours ago was yesterday; then it is a chat of that evening.
        let first = DayKey(recent, timeZone: timeZone) == today ? recent : at(21, 40, daysAgo: 1)
        return [
            chat(1, first, tr("Recovery: why?", "Erholung: warum?"), [
                (tr("Why is my recovery like this?", "Warum ist meine Erholung so?"),
                 tr("Your night was a little shorter than usual, and your pulse took its time to settle. One night like that is ordinary. A quiet evening helps most.",
                    "Deine Nacht war etwas kürzer als sonst, und dein Puls hat sich Zeit gelassen. Eine Nacht wie diese ist ganz normal. Am meisten hilft ein ruhiger Abend.")),
                (tr("Can I still go for a run?", "Kann ich trotzdem laufen gehen?"),
                 tr("Yes, an easy one fits. Go so slowly that you could talk.", "Ja, locker passt es. Lauf so langsam, dass du dabei reden könntest.")),
            ]),
            chat(2, at(20, 55, daysAgo: 1), tr("Coffee", "Kaffee"), [
                (tr("Until when is coffee fine?", "Bis wann ist Kaffee in Ordnung?"),
                 tr("Early afternoon is a good end for you. Coffee works for hours, even when you don't notice it.", "Am frühen Nachmittag ist bei dir ein guter Schluss. Kaffee wirkt stundenlang, auch wenn du nichts davon merkst.")),
            ]),
            chat(3, at(18, 20, daysAgo: 4), tr("Calm evenings", "Ruhige Abende"), pinned: true, brain: .onDevice, [
                (tr("How can I end my days more calmly?", "Wie komme ich abends besser zur Ruhe?"),
                 tr("Pick one thing that ends the day, always the same: a short walk, a few pages, dim light. Your body learns the sign after a while.",
                    "Such dir eine Sache aus, die den Tag beendet, immer dieselbe: ein kurzer Spaziergang, ein paar Seiten, gedimmtes Licht. Dein Körper lernt das Zeichen mit der Zeit.")),
                (tr("And if I come home late?", "Und wenn ich spät heimkomme?"),
                 tr("Then make it smaller, but do it. Five minutes still count as the sign.", "Dann mach es kleiner, aber mach es. Auch fünf Minuten sind das Zeichen.")),
            ]),
            chat(4, at(7, 35, daysAgo: 5), tr("Last night", "Letzte Nacht"), [
                (tr("How did I sleep?", "Wie habe ich geschlafen?"),
                 tr("Longer than usual, with few breaks. Your bedtime was close to the one I suggested.", "Länger als sonst und mit wenigen Pausen. Deine Schlafenszeit war nahe an meinem Vorschlag.")),
            ]),
            chat(5, at(12, 10, daysAgo: 12), tr("Strength without a gym", "Kraft ohne Studio"), brain: .onDevice, [
                (tr("How can I train strength at home?", "Wie trainiere ich zu Hause Kraft?"),
                 tr("Squats, push-ups against a table and rowing with a filled backpack cover most of it. Leave a day between two sessions.",
                    "Kniebeugen, Liegestütze am Tisch und Rudern mit einem vollen Rucksack decken das meiste ab. Lass zwischen zwei Einheiten einen Tag Pause.")),
            ]),
            chat(6, at(19, 5, daysAgo: 40), tr("First weeks back", "Die ersten Wochen zurück"), [
                (tr("I had a long break. Where do I start?", "Ich hatte eine lange Pause. Wo fange ich an?"),
                 tr("Where you are today. Two easy sessions a week are a good beginning, and the rest comes by itself.", "Da, wo du heute stehst. Zwei lockere Einheiten pro Woche sind ein guter Anfang, der Rest kommt von selbst.")),
            ]),
            chat(7, at(21, 15, daysAgo: 75), tr("What Hera can do", "Was Hera kann"), [
                (tr("What can you do?", "Was kannst du?"),
                 tr("I explain your scores, tell you how much training fits today and when to go to bed. I only use your own numbers.",
                    "Ich erkläre deine Werte und sage dir, wie viel Training heute passt und wann du schlafen gehst. Ich verwende nur deine eigenen Zahlen.")),
            ]),
        ]
    }

    private static func id(_ number: Int) -> UUID { UUID(uuidString: "D1000000-0000-4000-8000-00000000000\(number)")! }

    private static func chat(_ number: Int, _ start: Date, _ title: String, pinned: Bool = false, brain: BrainKind = .templates, _ talk: [(question: String, answer: String)]) -> ChatThread {
        var chat = BuddyChat()
        for (index, (question, answer)) in talk.enumerated() {
            let asked = start.addingTimeInterval(Double(index) * 150)
            // Fixed ids, so two pictures of the same screen are the same.
            func message(_ part: Int, _ role: ChatMessage.Role, _ text: String, _ date: Date) -> ChatMessage {
                ChatMessage(id: UUID(uuidString: "D1000000-0000-4000-900\(part)-0000000000\(number)\(index)")!, role: role, text: text, date: date, brain: role == .buddy ? brain : nil)
            }
            chat.add(message(1, .person, question, asked))
            chat.add(message(2, .buddy, answer, asked.addingTimeInterval(4)))
        }
        return ChatThread(id: id(number), title: ChatTitle(title, origin: .made), isPinned: pinned, startedAt: start, chat: chat)
    }
}
