import SwiftUI
import BinisoftKit
import HeraCore

/// Inviting somebody: first what they may see, then the invitation itself.
struct InviteView: View {
    @Environment(AppModel.self) private var app
    @State private var choice = CircleChoice.nothing
    @State private var name = ""
    @State private var made: UUID?

    var body: some View {
        // The Mac never sends, so an invitation made there would lead nowhere.
        if app.circle.canSend || app.circle.isDemo { page } else { HeraPage(topOnMac: Space.large) { CirclePhoneHint() } }
    }

    private var page: some View {
        CircleGate {
            if let link = app.circle.invitations.first(where: { $0.id == made }) {
                InvitationReady(link: link)
            } else if let made, let friend = app.circle.friends.first(where: { $0.link.origin == made }) {
                // The answer came while this page was still open.
                InvitationAnswered(id: friend.id)
            } else {
                form
            }
        }
        .onAppear {
            if name.isEmpty { name = CircleName.clean(app.store.person.name ?? "") }
            if app.circle.isDemo, LaunchOptions.current.screen == "invite:file" {
                choice = CircleChoice(topics: [.recovery, .sleep])
                name = "Lena"
                make()
            }
        }
    }

    private var form: some View {
        SettingsForm(title: tr("Invite somebody", "Jemanden einladen")) {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("What may this person see?", "Was darf diese Person sehen?")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Nothing is on. You can change it at any time.", "Nichts ist an. Du kannst es jederzeit ändern.")).font(.subheadline).foregroundStyle(Palette.label)
                }
                .padding(.vertical, 4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            CircleChoiceSections(name: nil, choice: $choice)
            CircleNameSection(name: $name)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if choice.isEmpty { Text(tr("You aren't showing anything yet.", "Du zeigst noch nichts.")).font(.footnote).foregroundStyle(Palette.label).padding(.top, Space.small) }
                CircleBottomButton(title: tr("Create invitation", "Einladung machen"), isEnabled: !CircleName.clean(name).isEmpty) { make() }
            }
            .barGround()
        }
    }

    private func make() {
        do {
            let id = try app.circle.invite(name: name, choice: choice)
            withAnimation(.snappy) { made = id }
        } catch {
            app.showCircleProblem(error)
        }
    }
}

/// The invitation is there and wants to go out.
private struct InvitationReady: View {
    let link: CircleLink

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var outgoing: CircleCenter.Outgoing?

    /// In the demo only the relay's own page: nobody could ever answer an invitation from there.
    private var address: URL? {
        app.circle.isDemo ? app.circle.host.flatMap { URL(string: "https://\($0)/i") } : app.circle.address(of: link.id)
    }

    var body: some View {
        SettingsForm(title: tr("Your invitation", "Deine Einladung")) {
            if let address { onTheWay(address) } else { byHand }
            Section {
                Button(role: .destructive) { withdraw() } label: { SettingsActionLabel(tr("Withdraw", "Zurückziehen"), symbol: "xmark", isDanger: true) }
            } footer: {
                SettingsFooter(validity)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if app.circle.isByHand { CircleBottomButton(title: tr("Send invitation", "Einladung schicken")) { outgoing = app.circleFile(for: link.id) }.barGround() }
        }
        .sharesCircleFile($outgoing) { app.circleFileWasSent($0) }
        .looks(for: link.id)
    }

    private var byHand: some View {
        Section {
            ForEach(Array(CircleTexts.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                    Text(verbatim: "\(index + 1)").font(.headline).monospacedDigit().foregroundStyle(Palette.accent).frame(minWidth: 18)
                    Text(step.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        } header: {
            SettingsHeader(tr("How it works", "So geht es"))
        } footer: {
            SettingsFooter(tr("The other person needs Hera on an iPhone or iPad. The invitation holds your name, but no numbers.",
                              "Die andere Person braucht Hera auf einem iPhone oder iPad. In der Einladung steht dein Name, aber kein Wert."))
        }
    }

    private func onTheWay(_ address: URL) -> some View {
        Section {
            VStack(spacing: Space.medium) {
                QRCode(text: address.absoluteString)
                Text(tr("For somebody next to you: point the camera at it and tap “Open in Hera”.", "Für jemanden neben dir: Kamera darauf halten und „In Hera öffnen“ tippen."))
                    .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.small)
            if app.circle.isDemo {
                // Says that the demo sends nothing.
                Button { outgoing = app.circleFile(for: link.id) } label: { sendLink }
            } else {
                ShareLink(item: address, message: Text(tr("I'd like to show you a few of my numbers in Hera. Open this on your iPhone:", "Ich möchte dir in Hera ein paar Werte von mir zeigen. Öffne das auf deinem iPhone:"))) { sendLink }
            }
        } footer: {
            SettingsFooter(tr("The other person needs Hera on an iPhone or iPad. The invitation holds your name, but no numbers. Once somebody has accepted, you confirm it under Together. Then your numbers go out by themselves.",
                              "Die andere Person braucht Hera auf einem iPhone oder iPad. In der Einladung steht dein Name, aber kein Wert. Hat jemand angenommen, bestätigst du das unter Miteinander. Danach gehen deine Werte von selbst hinaus."))
        }
    }

    private var sendLink: some View { SettingsActionLabel(tr("Send link", "Link schicken"), symbol: "square.and.arrow.up") }

    private var validity: String {
        guard case .invited(let until) = link.step(at: Date()) else { return tr("It has run out. Make a new one.", "Sie ist abgelaufen. Mach eine neue.") }
        let end = CircleTexts.until(until, now: Date())
        return tr("For one person, until \(end). You find it again under Together.", "Für eine Person, bis \(end). Du findest sie unter Miteinander wieder.")
    }

    private func withdraw() {
        dismiss()
        app.circle.withdraw(link.id)
    }
}

private struct InvitationAnswered: View {
    let id: UUID
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraPage(topOnMac: Space.large) {
            HeraCard {
                EmptyHint(hera: .encouraging, symbol: "envelope.open.fill", title: tr("There is an answer", "Es ist eine Antwort da"),
                          message: tr("Have a look who it is.", "Schau nach, wer es ist."), actionTitle: tr("Show", "Ansehen")) { app.open(.friend(id)) }
            }
        }
    }
}
