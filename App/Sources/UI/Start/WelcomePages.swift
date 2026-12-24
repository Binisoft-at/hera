import SwiftUI
import UserNotifications
import BinisoftKit
import HeraCore

// The single pages of the first minutes.

/// Who Hera is and what she isn't: the first thing anybody sees of her, and the only place where she is this large. All of it fits above the
/// button, so nobody has to find out that the page scrolls: the words come first, and she is as tall as the room they leave.
struct WelcomeHello: View {
    var body: some View {
        WelcomePage(mood: .idle, figureHeight: 168, isOneScreen: true, title: tr("Hello, I'm Hera", "Hallo, ich bin Hera"),
                    text: tr("I read what your devices measure and explain it calmly. I'm an assistant, not a doctor and not a medical device.",
                             "Ich lese, was deine Geräte messen, und erkläre es dir in Ruhe. Ich bin eine Assistentin, keine Ärztin und kein Medizinprodukt.")) {
            VStack(spacing: Space.small) {
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        row("person.fill", tr("I compare you with yourself first", "Ich vergleiche dich zuerst mit dir"),
                            tr("What is usual for you counts more than how others are doing.", "Was bei dir üblich ist, zählt mehr als der Vergleich mit anderen."))
                        row("function", tr("I show how I calculate", "Ich zeige, wie ich rechne"),
                            tr("Every number shows its parts.", "Jede Zahl zeigt dir ihre Teile."))
                        row("lock.fill", tr("No account needed", "Du brauchst kein Konto"),
                            tr("Your own devices work out every number, not a server.", "Deine eigenen Geräte rechnen jede Zahl selbst aus, kein Server."))
                    }
                }
                Link(destination: HeraLinks.privacy) {
                    Text(tr("Privacy", "Datenschutz")).font(.footnote).foregroundStyle(Palette.label).underline().frame(minWidth: 88, minHeight: 44).contentShape(.rect)
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        StartRow(symbol: symbol, tint: Palette.info, title: title, detail: text, trailing: nil).padding(.vertical, -Space.small)
    }
}

/// What Hera reads and why. Apple's question follows with the button below.
struct WelcomeHealth: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WelcomePage(mood: hasProblem ? .supportive : .explaining, title: tr("What I read and why", "Was ich lese und warum"),
                    text: tr("From sleep, pulse and movement I work out your values. You decide for each kind what I may read. Journal, programs and lab values work without it.",
                             "Aus Schlaf, Puls und Bewegung rechne ich deine Werte aus. Du entscheidest für jede Art, was ich lesen darf. Journal, Programme und Laborwerte gehen auch ohne.")) {
            VStack(spacing: Space.section) {
                state
                GuideReadingGroups()
                StartCard {
                    NavigationLink { GuideReadingPage() } label: {
                        StartRow(symbol: "text.magnifyingglass", tint: Palette.label, title: tr("Read more", "Mehr dazu"),
                                 detail: tr("What Hera writes, what she never reads, and how to change it later", "Was Hera schreibt, was sie nie liest und wie du es später änderst"))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var hasProblem: Bool {
        #if os(iOS)
        return app.health.sync?.problems.isEmpty == false
        #else
        return false
        #endif
    }

    @ViewBuilder private var state: some View {
        if app.health.isDemo {
            note("sparkles", tr("This is the demo with a made-up person. Nothing is asked here.", "Das ist die Demo mit einer erfundenen Person. Hier wird nichts gefragt."))
        } else {
            #if os(iOS)
            if app.health.sync?.phase == .unavailable {
                note("heart.slash", tr("This device has no Apple Health. Journal, programs and lab values work all the same.", "Dieses Gerät hat kein Apple Health. Journal, Programme und Laborwerte gehen trotzdem."))
            } else if app.health.hasBeenAsked {
                note("checkmark.circle", tr("Apple has already asked you. ", "Apple hat dich schon gefragt. ") + HealthReading.changeLater)
            } else {
                note("hand.tap", HealthReading.beforeAsking)
                if let problem = app.health.sync?.problems.first {
                    note("exclamationmark.circle", tr("That didn't work yet: \(problem) Please try again.", "Das hat noch nicht geklappt: \(problem) Versuch es bitte noch einmal."), Palette.worse)
                }
            }
            #endif
        }
    }

    private func note(_ symbol: String, _ text: String, _ tint: Color = Palette.info) -> some View {
        HeraCard {
            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                StartText(text)
            }
        }
    }
}

/// Name, photo and body. The name is what Hera calls the person from here on.
struct WelcomeProfile: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WelcomePage(mood: app.store.person.name == nil ? .listening : .encouraging, title: tr("Who are you?", "Wer bist du?"),
                    text: tr("Everything is optional. Birthday and sex make your biological age and heart zones right.",
                             "Alles ist freiwillig. Mit Geburtstag und Geschlecht stimmen biologisches Alter und Pulszonen.")) {
            ProfileForm()
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .numberPadDone()
    }
}

/// For the night in the morning and for reminders the person sets. Hera never knocks for anything else.
struct WelcomeNotifications: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var permission: UNAuthorizationStatus?
    @State private var isAsking = false

    var body: some View {
        WelcomePage(mood: permission == .authorized ? .encouraging : .idle, title: tr("I only speak up when you ask me to", "Ich melde mich nur, wenn du willst"),
                    text: PlatformInfo.isMac
                        ? tr("“Remind me of my magnesium at nine in the evening.” You tell me, I remember. There are no other notifications, and everything else works without them.",
                             "„Erinnere mich um neun am Abend an mein Magnesium.“ Du sagst es mir, ich denke daran. Andere Mitteilungen gibt es nicht, und alles andere geht auch ohne.")
                        : tr("In the morning, once you're up, I send you your night with your sleep, recovery and body signals. And I remind you of whatever you like. There are no other notifications, and everything else works without them.",
                             "Am Morgen, sobald du wach bist, schicke ich dir deine Nacht mit Schlaf, Erholung und Körpersignalen. Und ich erinnere dich, woran du magst. Andere Mitteilungen gibt es nicht, und alles andere geht auch ohne.")) {
            HeraCard { content.frame(maxWidth: .infinity) }
        }
        .task(id: scenePhase) { await look() }
        .animation(.snappy, value: permission)
    }

    @ViewBuilder private var content: some View {
        if app.health.isDemo {
            StartText(tr("In the demo, no notifications are sent.", "In der Demo werden keine Mitteilungen verschickt."))
        } else {
            switch permission {
            case nil: ProgressView().padding(Space.medium)
            case .notDetermined?:
                Button(action: ask) {
                    HStack(spacing: Space.small) {
                        if isAsking { ProgressView().controlSize(.small) } else { Image(systemName: "bell") }
                        Text(tr("Allow notifications", "Mitteilungen erlauben"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.hera).controlSize(.large)
                .disabled(isAsking)
            case .denied?:
                StartRow(symbol: "bell.slash", tint: Palette.label, title: tr("Switched off", "Ausgeschaltet"),
                         detail: tr("You can allow them at any time in the system settings under Notifications, Hera.", "Du kannst sie jederzeit in den Systemeinstellungen unter Mitteilungen, Hera, erlauben."), trailing: nil)
            default:
                StartRow(symbol: "bell.fill", tint: Palette.better, title: tr("Allowed", "Erlaubt"),
                         detail: tr("You can change everything in the settings under Notifications.", "Alles dazu änderst du in den Einstellungen unter Mitteilungen."), trailing: nil)
            }
        }
    }

    private func look() async {
        guard !app.health.isDemo else { return }
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func ask() {
        guard !isAsking else { return }
        isAsking = true
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await look()
            isAsking = false
        }
    }
}

/// Getting to know each other: the questionnaire now or later, the other apps for people who have them, and Claude as a choice.
struct WelcomePerson: View {
    @Environment(AppModel.self) private var app

    private var answered: Int { app.store.person.answers.values.count }

    var body: some View {
        WelcomePage(mood: answered > 0 ? .encouraging : .listening, title: tr("Let's get to know each other", "Lernen wir uns kennen"),
                    text: tr("Some things no watch can measure. A few questions make your Biological Age and my advice more exact.",
                             "Manches misst keine Uhr. Ein paar Fragen machen dein biologisches Alter und meinen Rat genauer.")) {
            VStack(spacing: Space.section) {
                StartCard {
                    NavigationLink(value: AppPlace.questionnaire) {
                        StartRow(symbol: answered > 0 ? "checkmark" : "questionmark.bubble.fill", tint: answered > 0 ? Palette.better : Palette.accent,
                                 title: answered > 0 ? tr("Go on with the questionnaire", "Fragebogen weiter ausfüllen") : tr("Fill in the questionnaire", "Fragebogen ausfüllen"),
                                 detail: answered > 0 ? (answered == 1 ? tr("1 answer so far", "Bisher 1 Antwort") : tr("\(answered) answers so far", "Bisher \(answered) Antworten"))
                                     : tr("A few minutes. Every question can be skipped, and it stays on this device.", "Ein paar Minuten. Jede Frage kannst du auslassen, und alles bleibt auf diesem Gerät."))
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(tr("For later, if you like", "Für später, wenn du magst"))
                    HeraCard(padding: 0) {
                        VStack(spacing: 0) {
                            if !SiblingApps.known.isEmpty {
                                NavigationLink(value: AppPlace.apps) {
                                    StartRow(symbol: "square.stack.3d.up.fill", tint: Palette.info, title: tr("Binisoft apps", "Binisoft-Apps"),
                                             detail: tr("George, Nina, Serena and the others tell me more about your days.", "George, Nina, Serena und die anderen erzählen mir mehr über deine Tage."))
                                        .padding(.horizontal, Space.large)
                                }
                                Hairline().padding(.leading, 64)
                            }
                            StartRow(symbol: "bubble.left.and.text.bubble.right.fill", tint: Palette.label, title: tr("Talk freely with Claude", "Frei reden mit Claude"),
                                     detail: tr("I answer without the internet. If you want longer conversations, connect Claude in the settings. You decide what is sent.",
                                                "Ich antworte ohne Internet. Für längere Gespräche verbindest du in den Einstellungen Claude. Du bestimmst, was gesendet wird."), trailing: nil)
                                .padding(.horizontal, Space.large)
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, Space.small)
                    }
                }
            }
        }
    }
}
