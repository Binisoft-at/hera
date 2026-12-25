import SwiftUI
import BinisoftKit
import HeraCore

/// What one person shows, and below it what they get to see of me.
struct FriendView: View {
    let id: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var outgoing: CircleCenter.Outgoing?
    @State private var asks: Question?
    @State private var newName = ""

    private enum Question { case pause, end, rename, code }

    private var circle: CircleCenter { app.circle }
    /// There is a relay, and the person has agreed to it.
    private var goesOutByItself: Bool { !circle.isByHand && !circle.needsConsent }

    var body: some View {
        if let friend = circle.friend(id) {
            page(friend)
        } else {
            CircleGone()
        }
    }

    private func page(_ friend: CircleCenter.Friend) -> some View {
        let name = friend.link.shownName, step = friend.link.step(at: Date())
        return ScrollViewReader { proxy in
            HeraPage(spacing: Space.section, topOnMac: Space.large) {
                FriendHead(friend: friend)
                if circle.needsConsent { CircleConsentCard() }
                if step == .toConfirm {
                    ConfirmCard(friend: friend, outgoing: $outgoing)
                } else {
                    if let card = friend.card, card.state == .sharing, !card.showsNothing {
                        FriendNumbers(card: card) { withAnimation(.snappy) { proxy.scrollTo(FriendTrend.place, anchor: .top) } }
                    }
                    if step == .waiting { waiting(friend) }
                    own(friend)
                }
            }
        }
        .navigationTitle(name)
        .inlineNavigationTitle()
        .toolbar { if circle.canSend, step != .toConfirm { ToolbarItem(placement: .primaryAction) { menu(friend).toolbarMenu() } } }
        .refreshable { await circle.look(every: 0) }
        .task { await circle.look(every: 20) }
        .looks(for: id, while: step == .waiting || step == .toConfirm)
        .sharesCircleFile($outgoing) { file in
            app.circleFileWasSent(file)
            // After a goodbye there is nobody left to show.
            if circle.friend(id) == nil { dismiss() }
        }
        .modifier(Questions(name: name, friend: friend, asks: $asks, newName: $newName, pause: { pause(true) }, sayGoodbye: { outgoing = app.circleFile(for: id, isGoodbye: true) },
                            end: end, rename: { change { $0.name = CircleName.clean(newName) } }))
    }

    // MARK: What they see

    private func waiting(_ friend: CircleCenter.Friend) -> some View {
        let name = friend.link.shownName, isSending = circle.isSendingAnswer(to: friend)
        // After a week asking helps more than waiting. By hand an answer nobody has opened by then no longer counts.
        let isLate = Date().timeIntervalSince(friend.link.began) > 7 * 86_400
        return HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(isSending && !isLate ? CircleTexts.sendingAnswer.text : CircleTexts.waiting(for: name).text)
                    .font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Text(waitingText(name, isLate: isLate, isSending: isSending))
                    .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                if !isSending, let code = friend.link.bond?.code { AskedForCode(name: name, code: code) }
                if circle.isByHand, circle.canSend {
                    Button(tr("Send answer", "Antwort schicken")) { send() }.buttonStyle(HeraButtonStyle(isMain: true, isWide: true)).controlSize(.large)
                }
                if isLate {
                    Button(tr("Stop sharing", "Nicht mehr teilen")) { asks = .end }.buttonStyle(HeraButtonStyle(isWide: true, tint: Palette.danger))
                }
            }
        }
    }

    private func waitingText(_ name: String, isLate: Bool, isSending: Bool) -> String {
        if isLate {
            // By hand their numbers would come as a file, so whoever shows none has perhaps said yes long ago.
            if circle.isByHand { return CircleTexts.nothingYet(name).text }
            return tr("\(name) hasn't confirmed so far. Ask about it, or stop sharing here and ask for a new invitation.",
                      "\(name) hat bis jetzt nicht bestätigt. Frag nach, oder beende es hier und bitte um eine neue Einladung.")
        }
        if isSending { return CircleTexts.sendingAnswerHint.text }
        guard circle.isByHand else { return tr("As soon as \(name) confirms, you see the numbers here.", "Sobald \(name) bestätigt, siehst du hier die Werte.") }
        return tr("\(name) needs your answer, confirms it and then sends you a file. Open it with Hera and you see the numbers here.",
                  "\(name) braucht deine Antwort, bestätigt sie und schickt dir danach eine Datei. Öffne sie mit Hera, dann siehst du die Werte hier.")
    }

    private func own(_ friend: CircleCenter.Friend) -> some View {
        let link = friend.link
        return HomeSection(title: tr("What you show", "Was du zeigst")) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    // Without the yes to the relay nothing of it would reach the other side. A break and an end do.
                    Button { app.open(.circleChoice(id)) } label: {
                        HStack(spacing: Space.medium) {
                            SymbolBadge(symbol: link.isPaused ? "pause.fill" : "eye.fill", tint: Palette.info)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(link.isPaused ? tr("You're taking a break", "Du machst Pause") : link.choice.summary).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                                Text(sentLine(friend)).font(.footnote).foregroundStyle(Palette.label)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: Space.small)
                            if !circle.needsConsent { OpensPage() }
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(circle.needsConsent)
                    .accessibilityElement(children: .combine)
                    if link.isPaused, circle.canSend {
                        Button(tr("Share again", "Weiter teilen")) { pause(false) }.buttonStyle(HeraButtonStyle(isWide: true))
                    }
                    if circle.isByHand, circle.canSend, link.step(at: Date()) != .waiting, !link.isPaused || !friend.isUpToDate {
                        Button(link.isPaused ? tr("Send the break", "Pause schicken") : tr("Send how I'm doing", "Meinen Stand schicken")) { send() }
                            .buttonStyle(HeraButtonStyle(isWide: true))
                    }
                    if goesOutByItself, circle.canSend, !circle.sendsFromHere(link) {
                        Button(CircleTexts.shareFromHere.text) { attempt { try circle.takeOver(id) } }.buttonStyle(HeraButtonStyle(isWide: true))
                    }
                    // A break has nothing in it, not even a wave.
                    if goesOutByItself, circle.sendsFromHere(link), !link.isPaused { wave(link) }
                }
            }
        }
    }

    private func sentLine(_ friend: CircleCenter.Friend) -> String {
        // Only the device that sends knows when it did. A break goes out from every one.
        guard circle.sendsFromHere(friend.link) || circle.canSend && friend.link.isPaused else {
            return circle.canSend ? CircleTexts.notFromHere.text : tr("Your iPhone or iPad sends this.", "Das schickt dein iPhone oder iPad.")
        }
        if let file = friend.handedOverAt, file > friend.sentAt ?? .distantPast, file >= friend.link.changedAt ?? .distantPast {
            return tr("Last sent as a file: \(CircleTexts.ago(file, now: Date()))", "Zuletzt als Datei geschickt: \(CircleTexts.ago(file, now: Date()))")
        }
        guard let sentAt = friend.sentAt else { return tr("Nothing sent from here yet", "Von hier noch nichts geschickt") }
        let ago = CircleTexts.ago(sentAt, now: Date())
        guard !friend.isUpToDate else { return tr("Last sent: \(ago)", "Zuletzt geschickt: \(ago)") }
        guard goesOutByItself, !circle.isDemo else { return tr("Changed, but not sent yet. Last sent: \(ago)", "Geändert, aber noch nicht geschickt. Zuletzt: \(ago)") }
        return tr("Changed, but not sent yet. Without internet Hera tries again when you open her. Last sent: \(ago)",
                  "Geändert, aber noch nicht geschickt. Ohne Internet versucht Hera es wieder, wenn du sie öffnest. Zuletzt: \(ago)")
    }

    /// The only reaction there is: once a day, without words and without a counter.
    private func wave(_ link: CircleLink) -> some View {
        let today = DayKey(Date()), hasWaved = link.waved == today
        return Button { change { $0.waved = today } } label: {
            Label(hasWaved ? tr("Waved", "Gewinkt") : tr("Wave", "Winken"), systemImage: hasWaved ? "checkmark" : "hand.wave")
        }
        .buttonStyle(HeraButtonStyle(isWide: true))
        .disabled(hasWaved)
    }

    // MARK: Doing something

    private func menu(_ friend: CircleCenter.Friend) -> some View {
        Menu {
            Button(tr("Rename", "Umbenennen"), systemImage: "pencil") {
                newName = friend.link.name
                asks = .rename
            }
            Button(tr("Security code", "Sicherheitscode"), systemImage: "lock") { asks = .code }
            if friend.link.isPaused {
                Button(tr("Share again", "Weiter teilen"), systemImage: "play") { pause(false) }
            } else {
                Button(tr("Take a break", "Pause machen"), systemImage: "pause") { asks = .pause }
            }
            // By hand the page has a button for it.
            if goesOutByItself { Button(tr("Send as a file", "Als Datei schicken"), systemImage: "square.and.arrow.up") { send() } }
            Divider()
            Button(tr("Stop sharing", "Nicht mehr teilen"), systemImage: "person.2.slash", role: .destructive) { asks = .end }
        } label: {
            Label(tr("More", "Mehr"), systemImage: "ellipsis")
        }
    }

    private func send() { outgoing = app.circleFile(for: id) }

    /// By hand the other side only learns of it with a file, so that comes right after.
    private func pause(_ isPaused: Bool) {
        guard attempt({ try circle.change(id) { $0.isPaused = isPaused } }), circle.isByHand, !circle.isDemo else { return }
        send()
    }

    private func change(_ edit: @escaping (inout CircleLink) -> Void) { attempt { try circle.change(id, edit) } }

    @discardableResult private func attempt(_ work: () throws -> Void) -> Bool {
        do { try work() } catch {
            app.showCircleProblem(error)
            return false
        }
        return true
    }

    private func end() {
        let text = CircleTexts.ended(circle.friend(id)?.link.shownName ?? "").text
        dismiss()
        circle.end(id)
        app.toasts.show(text, symbol: "person.2.slash")
    }

    /// The questions behind the menu, in one place so the page stays readable.
    private struct Questions: ViewModifier {
        let name: String
        let friend: CircleCenter.Friend
        @Binding var asks: Question?
        @Binding var newName: String
        let pause: () -> Void
        let sayGoodbye: () -> Void
        let end: () -> Void
        let rename: () -> Void

        @Environment(AppModel.self) private var app

        private func isAsking(_ question: Question) -> Binding<Bool> { Binding { asks == question } set: { if !$0, asks == question { asks = nil } } }

        func body(content: Content) -> some View {
            content
                .confirmationDialog(tr("Take a break?", "Pause machen?"), isPresented: isAsking(.pause), titleVisibility: .visible) {
                    Button(tr("Take a break", "Pause machen"), action: pause)
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                } message: { Text(pauseText) }
                .confirmationDialog(tr("Stop sharing with \(name)?", "Mit \(name) nicht mehr teilen?"), isPresented: isAsking(.end), titleVisibility: .visible) {
                    if app.circle.isByHand {
                        Button(tr("Send a goodbye", "Abmeldung schicken"), action: sayGoodbye)
                        Button(tr("End without one", "Ohne Abmeldung beenden"), role: .destructive, action: end)
                    } else {
                        Button(tr("Stop sharing", "Nicht mehr teilen"), role: .destructive, action: end)
                    }
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                } message: { Text(endText) }
                .alert(tr("Name", "Name"), isPresented: isAsking(.rename)) {
                    TextField(tr("Name", "Name"), text: $newName)
                    Button(tr("Save", "Sichern"), action: rename).disabled(CircleName.clean(newName).isEmpty)
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                } message: { Text(tr("Only you see this name.", "Diesen Namen siehst nur du.")) }
                .alert(friend.link.bond?.code ?? "", isPresented: isAsking(.code)) {
                    Button(tr("OK", "OK"), role: .cancel) {}
                } message: {
                    Text(tr("\(name) sees the same code under Security code. If it is another one, somebody sits in between: stop sharing then.",
                            "\(name) sieht unter „Sicherheitscode“ denselben Code. Ist es ein anderer, sitzt jemand dazwischen: Dann hör auf zu teilen."))
                }
        }

        private var pauseText: String {
            guard app.circle.isByHand else {
                return tr("\(name) then sees no numbers from you. You still see those of \(name).", "\(name) sieht dann keine Werte mehr von dir. Die Werte von \(name) siehst du weiter.")
            }
            return tr("Send \(name) the file that comes next. Until it is opened, your last numbers stay visible there, for 30 days at most.",
                      "Schick \(name) die Datei, die danach kommt. Bis sie geöffnet ist, bleibt dort dein letzter Stand sichtbar, höchstens 30 Tage.")
        }

        private var endText: String {
            guard app.circle.isByHand else {
                return tr("The Hera of \(name) deletes your numbers the next time it opens, after 30 days at the latest. You won't see \(name) any more either.",
                          "Die Hera von \(name) löscht deine Werte beim nächsten Öffnen, spätestens nach 30 Tagen. Auch du siehst \(name) dann nicht mehr.")
            }
            return tr("When \(name) opens your goodbye, your numbers are deleted there. Without it they disappear 30 days after your last ones. You won't see \(name) any more either.",
                      "Öffnet \(name) deine Abmeldung, werden deine Werte dort gelöscht. Ohne sie verschwinden sie 30 Tage nach deinem letzten Stand. Auch du siehst \(name) dann nicht mehr.")
        }
    }
}

/// Who it is and how old this is.
private struct FriendHead: View {
    let friend: CircleCenter.Friend

    var body: some View {
        let name = friend.link.shownName
        HStack(spacing: Space.large) {
            ProfilePhoto(name: name, photo: nil, size: 56).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title2.bold()).foregroundStyle(Palette.text)
                Text(friend.isSilent ? CircleTexts.silentHint.text : CircleTexts.status(friend.link.step(at: Date()), friend.card, name: name, now: Date()))
                    .font(.subheadline).foregroundStyle(Palette.label)
                if let waved = friend.card?.waved, DayKey(Date()) - waved <= 1 {
                    Label(tr("\(name) waves to you", "\(name) winkt dir"), systemImage: "hand.wave.fill").font(.subheadline).foregroundStyle(Palette.body)
                }
                if friend.problem == .newerVersion {
                    Text(tr("\(name) has a newer Hera. Update yours.", "\(name) hat eine neuere Hera. Aktualisiere deine.")).font(.footnote).foregroundStyle(Palette.worse)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
