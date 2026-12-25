import SwiftUI
import BinisoftKit
import HeraCore

/// What one person may see. Every change counts at once.
struct CircleChoiceEditor: View {
    let id: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var outgoing: CircleCenter.Outgoing?
    /// Only what was typed here. Otherwise a page left open would put the old name back over one from another device.
    @State private var typedName: String?

    var body: some View {
        if let friend = app.circle.friend(id) {
            SettingsForm(title: tr("What you show", "Was du zeigst")) {
                Group {
                    CircleChoiceSections(name: friend.link.shownName, choice: choice)
                    CircleNameSection(name: ownName)
                }
                .disabled(!app.circle.sendsFromHere(friend.link))
                if !app.circle.canSend {
                    Section { SettingsLabel(title: tr("You set this on your iPhone.", "Das stellst du auf deinem iPhone ein."), symbol: "iphone", tint: Palette.label) }
                } else if !app.circle.sendsFromHere(friend.link) {
                    Section {
                        SettingsLabel(title: CircleTexts.notFromHere.text, symbol: "iphone", tint: Palette.label)
                        if !app.circle.needsConsent {
                            Button { takeOver() } label: { SettingsActionLabel(CircleTexts.shareFromHere.text, symbol: "iphone") }
                        }
                    }
                } else if app.circle.isByHand {
                    Section {
                        Button { send() } label: { SettingsActionLabel(tr("Send how I'm doing", "Meinen Stand schicken"), symbol: "square.and.arrow.up") }
                    } footer: {
                        SettingsFooter(tr("\(friend.link.shownName) notices a change only once you send your numbers again.",
                                          "\(friend.link.shownName) merkt eine Änderung erst, wenn du deinen Stand wieder schickst."))
                    }
                }
            }
            .onSubmit { saveName() }
            .onDisappear { saveName() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { saveName() } }
            .sharesCircleFile($outgoing) { app.circleFileWasSent($0) }
        } else {
            CircleGone()
        }
    }

    private var choice: Binding<CircleChoice> {
        Binding { app.circle.friend(id)?.link.choice ?? .nothing } set: { new in change { $0.choice = new } }
    }

    private var ownName: Binding<String> {
        Binding { typedName ?? app.circle.friend(id)?.link.ownName ?? "" } set: { new in
            if new != ownName.wrappedValue { typedName = new }
        }
    }

    private func send() {
        saveName()
        outgoing = app.circleFile(for: id)
    }

    private func saveName() {
        defer { typedName = nil }
        guard let name = typedName.map(CircleName.clean), !name.isEmpty, app.circle.friend(id) != nil else { return }
        change { $0.ownName = name }
    }

    private func takeOver() {
        do { try app.circle.takeOver(id) } catch { app.showCircleProblem(error) }
    }

    private func change(_ edit: (inout CircleLink) -> Void) {
        do { try app.circle.change(id, edit) } catch { app.showCircleProblem(error) }
    }
}

/// Somebody who isn't here any more, for example after an end on another device.
struct CircleGone: View {
    var body: some View {
        HeraPage(topOnMac: Space.large) {
            HeraCard {
                EmptyHint(hera: .idle, symbol: "person.2.slash", title: tr("You no longer share", "Ihr teilt nicht mehr"),
                          message: tr("Nothing of this person is stored here any more.", "Von dieser Person ist hier nichts mehr gespeichert."))
            }
        }
    }
}

/// How the other side sees me.
struct CircleNameSection: View {
    @Binding var name: String

    var body: some View {
        Section {
            TextField(tr("Your name", "Dein Name"), text: $name, prompt: Text(tr("Your name", "Dein Name")).foregroundStyle(Palette.axis))
                .labelsHidden()
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.text)
                .frame(minHeight: 34)
                #if os(iOS)
                .textContentType(.givenName)
                .textInputAutocapitalization(.words)
                #endif
                .submitLabel(.done)
                .onChange(of: name) { _, new in if new.count > CircleName.longest { name = String(new.prefix(CircleName.longest)) } }
        } header: {
            SettingsHeader(tr("Your name", "Dein Name"))
        } footer: {
            SettingsFooter(tr("That's how they see you.", "So sieht dich die andere Person."))
        }
    }
}

/// One switch for each thing, and how far back it goes. Everything starts switched off.
struct CircleChoiceSections: View {
    /// nil while nobody has a name yet.
    let name: String?
    @Binding var choice: CircleChoice

    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(name.map { tr("\($0) sees", "\($0) sieht") } ?? tr("This person sees", "Diese Person sieht")).font(.footnote).foregroundStyle(Palette.label)
                Text(choice.summary).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
        ForEach(CircleTopic.Group.allCases, id: \.self) { group in
            let topics = offered(in: group)
            if !topics.isEmpty {
                Section(heading: group.title) {
                    ForEach(topics) { topic in
                        Toggle(isOn: isOn(topic)) { SettingsLabel(title: topic.title, symbol: topic.symbol, tint: topic.tint, note: topic.note) }
                        if topic == .goals, choice.topics.contains(.goals) { ForEach(goals) { goal(for: $0) } }
                    }
                }
            }
        }
        if CircleTopic.Group.allCases.allSatisfy({ offered(in: $0).isEmpty }) {
            Section {
                SettingsLabel(title: app.health.isPreparing || app.health.isReadingPast
                    ? tr("I'm still reading your values. In a moment you can choose here.", "Ich lese deine Werte noch. Gleich kannst du hier auswählen.")
                    : tr("There are no values to show yet. You can choose them later on this person's page.", "Es gibt noch keine Werte zum Zeigen. Du kannst sie später auf der Seite der Person auswählen."),
                              symbol: "info.circle", tint: Palette.label)
            }
        }
        Section {
            Picker(tr("How far back?", "Wie weit zurück?"), selection: $choice.span) {
                ForEach(CircleSpan.allCases) { span in Text(span.title).tag(span).accessibilityLabel(span.spokenTitle) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            SettingsHeader(tr("How far back?", "Wie weit zurück?"))
        } footer: {
            SettingsFooter(tr("Workouts go back 7 days at most, the night is always only the last one.", "Trainings reichen höchstens 7 Tage zurück, die Nacht ist immer nur die letzte."))
        }
    }

    private var goals: [StoredPlan<GoalPlan>] { app.store.goals.filter { !$0.isFinished } }

    /// A switch without any number behind it would only raise questions. One that is on stays, so it can be switched off.
    private func offered(in group: CircleTopic.Group) -> [CircleTopic] {
        CircleTopic.allCases.filter { topic in
            guard topic.group == group else { return false }
            if choice.topics.contains(topic) { return true }
            return switch topic {
            case .goals: !goals.isEmpty
            case .night: app.health.records.values.contains { $0.night != nil }
            case .workouts: app.health.records.values.contains { !$0.workouts.isEmpty }
            default: topic.metrics.contains { app.health.series[$0]?.isEmpty == false }
            }
        }
    }

    private func isOn(_ topic: CircleTopic) -> Binding<Bool> {
        Binding { choice.topics.contains(topic) } set: { isOn in
            withAnimation(.snappy) {
                if isOn { choice.topics.insert(topic) } else { choice.topics.remove(topic) }
                // Picked once more, a goal is a new decision.
                if topic == .goals, !isOn { choice.goals = [] }
            }
        }
    }

    private func goal(for plan: StoredPlan<GoalPlan>) -> some View {
        Toggle(isOn: Binding { choice.goals.contains(plan.key) } set: { isOn in
            if isOn { choice.goals.insert(plan.key) } else { choice.goals.remove(plan.key) }
        }) {
            SettingsTitle(plan.content.title.isEmpty ? plan.content.metric.title : plan.content.title).padding(.leading, 42)
        }
    }
}

extension CircleTopic {
    var tint: Color {
        switch self {
        case .night: ScoreKind.sleep.ink
        case .workouts: ScoreKind.strain.ink
        case .goals: Palette.better
        default: metrics[0].tint
        }
    }
}
