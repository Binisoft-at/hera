import SwiftUI
import BinisoftKit
import HeraCore

/// The people who share with each other.
struct CircleView: View {
    @Environment(AppModel.self) private var app
    @State private var outgoing: CircleCenter.Outgoing?

    private var circle: CircleCenter { app.circle }
    private var asking: [CircleCenter.Friend] { circle.friends.filter { $0.link.step(at: Date()) == .toConfirm } }
    private var others: [CircleCenter.Friend] { circle.friends.filter { $0.link.step(at: Date()) != .toConfirm } }

    var body: some View {
        HeraPage(spacing: Space.section, topOnMac: Space.large) {
            if CirclePhoneHint.isNeeded(app) {
                CirclePhoneHint()
            } else {
                people
            }
        }
        .navigationTitle(CircleTexts.title)
        .toolbar {
            if circle.canSend, !circle.friends.isEmpty || !circle.invitations.isEmpty {
                ToolbarItem(placement: .primaryAction) { Button(tr("Invite somebody", "Jemanden einladen"), systemImage: "person.badge.plus") { app.open(.invite) } }
            }
        }
        .refreshable { await circle.look(every: 0) }
        .task { await circle.look(every: 20) }
        .sharesCircleFile($outgoing) { app.circleFileWasSent($0) }
    }

    @ViewBuilder private var people: some View {
        if circle.needsConsent { CircleConsentCard() }
        // Somebody may answer the question on another device.
        ForEach(asking) { ConfirmCard(friend: $0, outgoing: $outgoing).looks(for: $0.id) }
        if circle.friends.isEmpty, circle.invitations.isEmpty {
            if circle.canSend {
                HeraCard {
                    EmptyHint(hera: .idle, symbol: "person.2.fill", title: tr("Show somebody how you're doing", "Zeig jemandem, wie es dir geht"),
                              message: tr("You choose for every person what they see. They can show you theirs too.", "Du wählst für jede Person, was sie sieht. Und sie kann dir ihre Werte zeigen."),
                              actionTitle: tr("Invite somebody", "Jemanden einladen")) { app.open(.invite) }
                }
            } else {
                CirclePhoneHint()
            }
        }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                FriendList(friends: others)
                if others.contains(where: { $0.problem == .offline || $0.problem == .busy }) {
                    CircleFootnote(symbol: "wifi.slash", text: tr("No connection. This is the last state.", "Keine Verbindung. Das ist der letzte Stand."))
                }
                if circle.isByHand {
                    CircleFootnote(symbol: "paperplane", text: tr("New numbers come as a file. Send each other how you're doing whenever you like, and open what you get with Hera.",
                                                                  "Neue Werte kommen als Datei. Schickt euch euren Stand, wann ihr mögt, und öffnet mit Hera, was ihr bekommt."))
                }
            }
        }
        if !circle.invitations.isEmpty {
            HomeSection(title: tr("Open invitations", "Offene Einladungen")) {
                RowCard {
                    VStack(spacing: 0) {
                        ForEach(circle.invitations) { link in
                            if link.id != circle.invitations.first?.id { Hairline() }
                            // Whoever has just shown the code waits here for the answer.
                            InvitationRow(link: link, outgoing: $outgoing).looks(for: link.id, while: link.id == circle.invitations.first?.id)
                        }
                    }
                }
            }
        }
        CircleFootnote(symbol: "lock.fill", text: tr("Encrypted from device to device. Only the two of you can read it.", "Verschlüsselt von Gerät zu Gerät. Nur ihr zwei könnt es lesen."))
    }
}

/// The Mac never sends, so everything begins on the iPhone. Without a relay the files are opened there too, and a Mac has nothing to show.
struct CirclePhoneHint: View {
    @Environment(AppModel.self) private var app

    @MainActor static func isNeeded(_ app: AppModel) -> Bool { !app.circle.canSend && app.circle.isByHand && !app.circle.isDemo }

    var body: some View {
        HeraCard {
            if app.circle.isByHand {
                EmptyHint(hera: .explaining, symbol: "iphone", title: tr("This lives on your iPhone", "Das läuft über dein iPhone"),
                          message: tr("Open Hera there to invite somebody and to see their numbers.", "Öffne Hera dort, um jemanden einzuladen und die Werte der anderen zu sehen."))
            } else {
                EmptyHint(hera: .explaining, symbol: "iphone", title: tr("This starts on your iPhone", "Das beginnt auf deinem iPhone"),
                          message: tr("Open Hera there to invite somebody. After that you see their numbers here too.", "Öffne Hera dort, um jemanden einzuladen. Danach siehst du die Werte auch hier."))
            }
        }
    }
}

/// An invitation nobody has answered yet: send it once more or take it back.
private struct InvitationRow: View {
    let link: CircleLink
    @Binding var outgoing: CircleCenter.Outgoing?

    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: "envelope.fill", tint: Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Invitation, \(CircleTexts.ago(link.began, now: Date()))", "Einladung, \(CircleTexts.ago(link.began, now: Date()))"))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(validity).font(.footnote).foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.small)
            Menu {
                if isOpen, app.circle.isByHand { Button(tr("Send again", "Noch einmal schicken"), systemImage: "square.and.arrow.up") { outgoing = app.circleFile(for: link.id) } }
                if isOpen, let url = app.circle.address(of: link.id) { ShareLink(tr("Send link", "Link schicken"), item: url) }
                Button(isOpen ? tr("Withdraw", "Zurückziehen") : tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { withAnimation(.snappy) { app.circle.withdraw(link.id) } }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Palette.accent).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(tr("More for this invitation", "Mehr zu dieser Einladung"))
        }
        .frame(minHeight: 56)
    }

    private var isOpen: Bool { if case .invited = link.step(at: Date()) { true } else { false } }

    private var validity: String {
        guard case .invited(let until) = link.step(at: Date()) else { return tr("Has run out", "Abgelaufen") }
        return tr("Can be answered until \(CircleTexts.until(until, now: Date()))", "Gilt bis \(CircleTexts.until(until, now: Date()))")
    }
}
