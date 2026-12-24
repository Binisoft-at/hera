import SwiftUI
import BinisoftKit
import HeraCore

/// Something that arrived as a file or a link: an invitation to answer, or the words why it can't be used.
struct LetterView: View {
    let data: Data

    @Environment(AppModel.self) private var app
    @State private var received: CircleCenter.Received?

    var body: some View {
        Group {
            switch received {
            case .invitation(let invite)?: CircleGate { AcceptView(invite: invite) }
            case .message(let text)?: message(text.text)
            case .friend(let id)?: Color.clear.onAppear { app.open(.friend(id)) }
            case nil: Color.clear
            }
        }
        .onAppear { received = received ?? app.circle.received(data) }
        // Two letters in a row are two pages.
        .id(data)
    }

    private func message(_ text: String) -> some View {
        HeraPage(topOnMac: Space.large) {
            HeraCard {
                EmptyHint(hera: .explaining, symbol: "envelope.badge.shield.half.filled", title: CircleTexts.title, message: text,
                          actionTitle: tr("Show people", "Personen ansehen")) { app.open(.circle) }
            }
        }
    }
}

/// The answer to an invitation: what I show in return, or nothing.
private struct AcceptView: View {
    let invite: CircleInvite

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var choice = CircleChoice.nothing
    @State private var name = ""
    @State private var accepted: UUID?

    private var host: String { invite.name.isEmpty ? tr("Somebody", "Jemand") : invite.name }

    var body: some View {
        if let accepted, let friend = app.circle.friend(accepted) { AnswerReady(friend: friend) } else { form }
    }

    private var form: some View {
        SettingsForm(title: tr("Invitation", "Einladung")) {
            Section {
                VStack(spacing: Space.medium) {
                    ProfilePhoto(name: invite.name, photo: nil, size: 72).accessibilityHidden(true)
                    Text(tr("\(host) would like to share with you", "\(host) möchte mit dir teilen")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Do you know who sent you this? Only accept from people you know.", "Weißt du, wer dir das geschickt hat? Nimm nur von Leuten an, die du kennst."))
                        .font(.subheadline).foregroundStyle(Palette.body)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.small)
                .accessibilityElement(children: .combine)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("What do you show \(host)?", "Was zeigst du \(host)?")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Nothing is fine too.", "Nichts ist auch in Ordnung.")).font(.subheadline).foregroundStyle(Palette.label)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            CircleChoiceSections(name: host, choice: $choice)
            CircleNameSection(name: $name)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                CircleBottomButton(title: tr("Accept", "Annehmen"), isEnabled: !CircleName.clean(name).isEmpty) { accept() }
                Button { dismiss() } label: {
                    Text(tr("No thanks", "Nein danke")).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
            }
            .barGround()
        }
        .onAppear { if name.isEmpty { name = CircleName.clean(app.store.person.name ?? "") } }
    }

    private func accept() {
        do {
            let id = try app.circle.accept(invite, name: name, choice: choice)
            withAnimation(.snappy) { accepted = id }
        } catch {
            app.showCircleProblem(error)
        }
    }
}

/// By hand the answer still has to go out, and that is the step people forget.
private struct AnswerReady: View {
    let friend: CircleCenter.Friend

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var outgoing: CircleCenter.Outgoing?
    @State private var isSent = false

    private var name: String { friend.link.shownName }
    private var isDone: Bool { isSent || !app.circle.isByHand }

    var body: some View {
        HeraPage(topOnMac: Space.large) {
            HeraCard {
                EmptyHint(hera: isDone ? .celebrating : .explaining, symbol: isDone ? "checkmark.circle" : "envelope.fill",
                          title: isDone ? tr("Done", "Fertig") : tr("Now send your answer", "Jetzt noch die Antwort schicken"), message: message)
            }
            if !isDone { CircleFootnote(symbol: "info.circle", text: tr("If you leave this for later, you find the answer on the page of \(name).", "Willst du das später machen, findest du die Antwort auf der Seite von \(name).")) }
        }
        .navigationTitle(tr("Invitation", "Einladung"))
        .inlineNavigationTitle()
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if isDone { CircleBottomButton(title: tr("Close", "Schließen")) { dismiss() } } else {
                CircleBottomButton(title: tr("Send answer", "Antwort schicken")) { outgoing = app.circleFile(for: friend.id) }
            }
        }
        .sharesCircleFile($outgoing) { file in
            app.circleFileWasSent(file)
            withAnimation(.snappy) { isSent = true }
        }
    }

    private var message: String {
        if !app.circle.isByHand { return tr("As soon as \(name) confirms, you see the numbers here.", "Sobald \(name) bestätigt, siehst du hier die Werte.") }
        if isSent {
            return tr("\(name) opens your answer and then sends you a file. Open it with Hera and you see the numbers.",
                      "\(name) öffnet deine Antwort und schickt dir danach eine Datei. Öffne sie mit Hera, dann siehst du die Werte.")
        }
        return friend.link.choice.isEmpty
            ? tr("It says that you accept. You aren't showing any numbers.", "Darin steht, dass du annimmst. Du zeigst keine Werte.")
            : tr("It says that you accept, and brings what you picked: \(friend.link.choice.summary).", "Darin steht, dass du annimmst, und was du ausgewählt hast: \(friend.link.choice.summary).")
    }
}
