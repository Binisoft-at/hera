import SwiftUI
import BinisoftKit
import HeraCore

/// "I'm reading your earlier days": how far she is, and that nobody has to wait for it.
struct WelcomeProgress: View {
    /// Back to the page with the permission or the link.
    let connect: () -> Void
    @Environment(AppModel.self) private var app
    /// Hera is only glad about what was finished in front of the person, not about something that was done long ago.
    @State private var hasJustFinished = false

    var body: some View {
        let state = app.readingState
        return WelcomePage(mood: hasJustFinished ? .celebrating : state.mood, title: state.title, text: state.text) {
            VStack(spacing: Space.section) {
                HeraCard { WelcomeReadingBar(state: state) }
                if state.needsConnection {
                    Button(action: connect) { Text(PlatformInfo.isMac ? tr("Connect the iPhone", "iPhone verbinden") : tr("Look at Apple Health", "Apple Health ansehen")).frame(maxWidth: .infinity) }
                        .buttonStyle(.hera).controlSize(.large)
                }
                next
            }
        }
        .animation(.smooth, value: state)
        .onChange(of: state.isDone) { _, isDone in hasJustFinished = isDone }
        .sensoryFeedback(.success, trigger: state.isDone) { _, isDone in isDone }
    }

    private var next: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What happens next", "Wie es weitergeht"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    StartStep(number: 1, title: tr("Today", "Heute"), text: tr("You see your first scores as soon as the last weeks are read.", "Du siehst die ersten Scores, sobald die letzten Wochen gelesen sind."))
                    StartStep(number: 2, title: tr("After about two weeks", "Nach etwa zwei Wochen"), text: tr("I know your usual ranges well enough to notice when something is different.", "Ich kenne deine üblichen Bereiche gut genug, um zu merken, wenn etwas anders ist."))
                    StartStep(number: 3, title: tr("With your journal", "Mit deinem Journal"), text: tr("Patterns appear: what goes together with good nights and rested mornings.", "Es zeigen sich Muster: was mit guten Nächten und erholten Morgen zusammenhängt."))
                }
            }
        }
    }
}

/// The bar with its numbers.
private struct WelcomeReadingBar: View {
    let state: ReadingState

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.label).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                if let share = state.share { Text(HeraFormat.number(share * 100) + "\u{00A0}%").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text).contentTransition(.numericText(value: share)) }
            }
            if let share = state.share {
                ProgressView(value: share).tint(Palette.text)
            } else if state.isBusy {
                ProgressView().progressViewStyle(.linear).tint(Palette.text)
            }
            if let note = state.note { Text(note).font(.footnote).monospacedDigit().foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - How far the reading is

enum ReadingState: Equatable {
    case demo
    /// No permission asked yet, or this device has no Apple Health.
    case notConnected
    case recent
    case history(done: Int, total: Int)
    case locked
    case calculating
    /// Apple Health gave nothing at all.
    case empty
    case paused
    /// `days` in the archive; `isLimited` when only the last 30 days are shared.
    case done(days: Int, isLimited: Bool)
    case waitingForPhone, phoneSending

    var isDone: Bool { switch self { case .done, .demo: true; default: false } }
    var isBusy: Bool { switch self { case .recent, .calculating, .phoneSending, .history: true; default: false } }
    var needsConnection: Bool { switch self { case .notConnected, .empty, .waitingForPhone: true; default: false } }

    var share: Double? {
        guard case .history(let done, let total) = self, total > 0 else { return nil }
        return min(1, max(0, Double(done) / Double(total)))
    }

    var mood: BuddyMood {
        switch self {
        case .done, .notConnected: .encouraging
        case .demo: .idle
        case .recent, .history, .calculating, .phoneSending: .thinking
        case .locked, .paused: .resting
        case .waitingForPhone: .explaining
        case .empty: .uncertain
        }
    }

    var title: String {
        switch self {
        case .demo, .done: tr("I'm ready", "Ich bin so weit")
        case .notConnected: tr("We can start like this too", "Es geht auch so")
        case .recent, .history, .calculating, .locked, .paused, .phoneSending: tr("I'm reading your earlier days", "Ich lese deine bisherigen Tage")
        case .empty: tr("I don't see any data yet", "Ich sehe noch keine Daten")
        case .waitingForPhone: tr("Now the iPhone", "Jetzt das iPhone")
        }
    }

    var text: String {
        switch self {
        case .demo: tr("The demo shows a made-up person with four months of data.", "Die Demo zeigt eine erfundene Person mit vier Monaten Daten.")
        case .done: tr("Your days are read and calculated. Have a look.", "Deine Tage sind gelesen und berechnet. Schau dich um.")
        case .notConnected: tr("Journal, programs and lab values work without Apple Health. The scores need it. You can catch up on it at any time.",
                               "Journal, Programme und Laborwerte gehen ohne Apple Health. Die Scores brauchen es. Du kannst das jederzeit nachholen.")
        case .recent, .history, .calculating, .phoneSending: tr("You don't have to wait. It goes on by itself while you look around.", "Du musst nicht warten. Es geht von selbst weiter, während du dich umsiehst.")
        case .locked: tr("Apple Health is closed while the iPhone is locked. It goes on as soon as you unlock it.", "Apple Health ist zu, solange das iPhone gesperrt ist. Es geht weiter, sobald du es entsperrst.")
        case .paused: tr("The rest follows the next time you open Hera.", "Der Rest folgt, wenn du Hera das nächste Mal öffnest.")
        case .empty: HealthReading.deniedLooksEmpty
        case .waitingForPhone: tr("Your numbers arrive as soon as both devices are open in the same Wi-Fi.", "Deine Zahlen kommen an, sobald beide Geräte offen und im selben WLAN sind.")
        }
    }

    /// Next to the bar.
    var label: String {
        switch self {
        case .demo: tr("Made-up data is ready", "Erfundene Daten sind bereit")
        case .notConnected: tr("Apple Health isn't connected", "Apple Health ist nicht verbunden")
        case .recent: tr("The last weeks", "Die letzten Wochen")
        case .history: tr("Your history", "Deine Vorgeschichte")
        case .locked: tr("Waiting for the iPhone to unlock", "Wartet auf das entsperrte iPhone")
        case .calculating: tr("Working out your scores", "Deine Scores werden berechnet")
        case .empty: tr("Nothing found in Apple Health", "Nichts in Apple Health gefunden")
        case .paused: tr("Taking a break", "Kurze Pause")
        case .done: tr("Everything is read", "Alles gelesen")
        case .waitingForPhone: tr("Waiting for your iPhone", "Wartet auf dein iPhone")
        case .phoneSending: tr("Your iPhone is sending", "Dein iPhone schickt gerade")
        }
    }

    var note: String? {
        switch self {
        case .history(let done, let total):
            return tr("\(number(done)) of \(number(total)) days, newest first", "\(number(done)) von \(number(total)) Tagen, die neuesten zuerst")
        case .done(let days, let isLimited):
            let count = days == 1 ? tr("1 day", "1 Tag") : tr("\(number(days)) days", "\(number(days)) Tage")
            return isLimited ? count + ". " + tr("You shared only the last 30 days. With all recorded data I know you better.", "Du hast nur die letzten 30 Tage freigegeben. Mit allen Daten kenne ich dich besser.") : count
        default: return nil
        }
    }

    private func number(_ value: Int) -> String { HeraFormat.number(Double(value)) }
}

extension AppModel {
    /// The reading of Apple Health (or of the iPhone's results on the Mac) as one sentence and one bar.
    var readingState: ReadingState {
        if health.isDemo { return .demo }
        let days = health.span.map { $0.upperBound - $0.lowerBound + 1 } ?? 0
        guard !health.isMirror else {
            if macLink?.state == .working { return .phoneSending }
            return days > 0 ? .done(days: days, isLimited: false) : .waitingForPhone
        }
        #if os(iOS)
        guard let sync = health.sync else { return .notConnected }
        switch sync.phase {
        case .unavailable, .notAsked: return .notConnected
        case .readingNew where !sync.isPastRead: return .recent
        case .readingHistory(let done, let total): return .history(done: done, total: total)
        case .waitingForUnlock: return .locked
        case .idle, .readingNew: break
        }
        guard sync.lastRead != nil else { return .paused }
        if sync.firstDay == nil { return .empty }
        if health.isCalculating { return .calculating }
        guard sync.isPastRead else { return .paused }
        return .done(days: max(days, 1), isLimited: sync.sharedSince != nil)
        #else
        return .notConnected
        #endif
    }
}

#if os(iOS)
private extension HealthSync {
    /// Everything that is shared with Hera is in the archive.
    var isPastRead: Bool {
        guard let oldestRead, let firstDay else { return false }
        return oldestRead <= max(firstDay, sharedSince ?? firstDay)
    }
}
#endif
