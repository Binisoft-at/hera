import SwiftUI
import HeraCore

/// Somebody has answered the invitation. Nothing goes to them and nothing of theirs is shown before a yes.
struct ConfirmCard: View {
    let friend: CircleCenter.Friend
    /// The page keeps the share sheet, because this card is gone after the yes.
    @Binding var outgoing: CircleCenter.Outgoing?

    @Environment(AppModel.self) private var app
    @State private var asksToEnd = false

    private var name: String { friend.link.shownName }

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    ProfilePhoto(name: name, photo: nil, size: 44).accessibilityHidden(true)
                    Text(tr("\(name) has accepted", "\(name) hat angenommen")).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Text(tr("Was that really \(name)? Compare the code if you want to be sure: you both see the same one.",
                        "War das wirklich \(name)? Vergleich den Code, wenn du sichergehen willst: Ihr seht beide denselben."))
                    .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                SecurityCode(code: friend.link.bond?.code ?? "")
                Text(app.circle.isByHand ? tr("After your yes you send your numbers as a file.", "Nach deinem Ja schickst du deine Werte als Datei.")
                    : tr("After your yes your numbers go out by themselves.", "Nach deinem Ja gehen deine Werte von selbst hinaus."))
                    .font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                Button(tr("Yes, that's \(name)", "Ja, das ist \(name)")) { confirm() }
                    .buttonStyle(HeraButtonStyle(isMain: true, isWide: true))
                    .controlSize(.large)
                    // The device where somebody says yes is the one that sends, and without the consent it couldn't.
                    .disabled(app.circle.needsConsent)
                Button(tr("No, end it", "Nein, beenden")) { asksToEnd = true }
                    .buttonStyle(HeraButtonStyle(isWide: true, tint: Palette.danger))
            }
        }
        .confirmationDialog(tr("End it with \(name)?", "Mit \(name) beenden?"), isPresented: $asksToEnd, titleVisibility: .visible) {
            Button(tr("End it", "Beenden"), role: .destructive) { app.circle.end(friend.id) }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("\(name) has seen nothing from you. If it was somebody else, make a new invitation.",
                    "\(name) hat nichts von dir gesehen. War es jemand anderer, mach eine neue Einladung."))
        }
    }

    private func confirm() {
        do {
            try app.circle.confirm(friend.id)
            if app.circle.isByHand, !app.circle.isDemo { outgoing = app.circleFile(for: friend.id) }
        } catch {
            app.showCircleProblem(error)
        }
    }
}

/// The same code for whoever accepted, so there is something to compare when the other person asks.
struct AskedForCode: View {
    let name: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SecurityCode(code: code)
            Text(CircleTexts.codeHint(name).text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Twelve letters that both devices worked out by themselves.
struct SecurityCode: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.title3.monospaced().weight(.semibold))
            .foregroundStyle(Palette.text)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(.vertical, Space.small)
            .frame(maxWidth: .infinity)
            .background(Palette.raised, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(tr("Security code", "Sicherheitscode"))
            // Letter by letter, as somebody would read it out.
            .accessibilityValue(code.map { $0 == "-" ? "," : String($0) }.joined(separator: " "))
    }
}
