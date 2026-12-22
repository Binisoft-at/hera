import SwiftUI
import BinisoftKit
import HeraCore

/// The Mac has no Apple Health. The iPhone does the reading and sends its results over the own Wi-Fi.
struct WelcomeMac: View {
    @Environment(AppModel.self) private var app

    private var mood: BuddyMood {
        if case .failed? = app.macLink?.state { return .supportive }
        return app.macLink?.lastTransfer == nil ? .explaining : .encouraging
    }

    var body: some View {
        WelcomePage(mood: mood, title: tr("Connect your iPhone", "Verbinde dein iPhone"),
                    text: tr("Apple Health lives on your iPhone. Hera there reads and calculates, and sends everything to this Mac.",
                             "Apple Health gibt es auf dem iPhone. Hera liest und rechnet dort und schickt dir alles auf diesen Mac.")) {
            VStack(spacing: Space.section) {
                HeraCard { WelcomeLinkState() }
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(tr("This is how it works", "So geht es"))
                    HeraCard {
                        VStack(alignment: .leading, spacing: Space.large) {
                            StartStep(number: 1, title: tr("Open Hera on your iPhone", "Öffne Hera auf deinem iPhone"),
                                      text: tr("And allow Apple Health there.", "Und erlaube dort Apple Health."))
                            StartStep(number: 2, title: tr("Switch on the link to your Mac", "Schalte die Verbindung zum Mac ein"),
                                      text: tr("In Hera on the iPhone: Settings, Link to your Mac.", "In Hera am iPhone: Einstellungen, Verbindung zum Mac."))
                            StartStep(number: 3, title: tr("Stay in the same Wi-Fi", "Bleib im selben WLAN"),
                                      text: tr("Both apps are open for a moment. Later the new numbers come by themselves whenever you open Hera on the iPhone.",
                                               "Beide Apps sind kurz offen. Später kommen neue Zahlen von selbst, sobald du Hera am iPhone öffnest."))
                        }
                    }
                }
                if let link = app.macLink, link.isOn { WelcomeLinkCode(link: link) }
                Text(tr("Encrypted and straight from device to device. Health data never goes through iCloud. Your journal and your programs come by iCloud.",
                        "Verschlüsselt und direkt von Gerät zu Gerät. Gesundheitsdaten gehen nie über iCloud. Journal und Programme kommen über iCloud."))
                    .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center)
            }
        }
    }
}

/// What the link is doing right now.
struct WelcomeLinkState: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let link = app.macLink {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    if link.state == .working { ProgressView().controlSize(.small).frame(width: 36, height: 36) } else { SymbolBadge(symbol: symbol(link), tint: tint(link), size: 36) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(link)).font(.headline).foregroundStyle(Palette.text)
                        Text(detail(link)).font(.subheadline).foregroundStyle(Palette.label)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if !link.isOn {
                    Button { link.setOn(true) } label: { Text(tr("Switch on the link", "Verbindung einschalten")).frame(maxWidth: .infinity) }.linkButton()
                } else if case .failed = link.state {
                    Button {
                        link.stop()
                        link.start()
                    } label: { Text(tr("Try again", "Noch einmal versuchen")).frame(maxWidth: .infinity) }.linkButton()
                }
            }
            .animation(.snappy, value: link.state)
            .sensoryFeedback(.success, trigger: link.lastTransfer)
        } else {
            StartRow(symbol: "sparkles", tint: Palette.label, title: tr("Not needed in the demo", "In der Demo nicht nötig"), detail: tr("The made-up data is here already.", "Die erfundenen Daten sind schon da."), trailing: nil)
        }
    }

    private func title(_ link: MacLink) -> String {
        switch link.state {
        case .off: tr("Switched off", "Ausgeschaltet")
        case .waiting: link.lastTransfer == nil ? tr("Waiting for your iPhone", "Wartet auf dein iPhone") : tr("Connected", "Verbunden")
        case .working: tr("Your iPhone is sending", "Dein iPhone schickt gerade")
        case .failed: tr("Interrupted", "Unterbrochen")
        }
    }

    private func detail(_ link: MacLink) -> String {
        if case .failed(let reason) = link.state { return reason }
        guard let last = link.lastTransfer else {
            return link.isOn ? tr("Ready. As soon as the iPhone is in the same Wi-Fi, it begins.", "Bereit. Sobald das iPhone im selben WLAN ist, geht es los.")
                : tr("Switch it on to receive your numbers.", "Schalte sie ein, um deine Zahlen zu bekommen.")
        }
        let from = link.partner.map { $0 + ", " } ?? ""
        return from + last.startText
    }

    private func symbol(_ link: MacLink) -> String {
        switch link.state {
        case .off: "circle.slash"
        case .waiting, .working: link.lastTransfer == nil ? "iphone" : "checkmark"
        case .failed: "wifi.exclamationmark"
        }
    }

    private func tint(_ link: MacLink) -> Color {
        switch link.state {
        case .off: Palette.label
        case .waiting, .working: link.lastTransfer == nil ? Palette.info : Palette.better
        case .failed: Palette.worse
        }
    }
}

/// For people without iCloud Keychain: the iPhone shows a code, and it is typed in here.
private struct WelcomeLinkCode: View {
    let link: MacLink
    @State private var isOpen = false
    @State private var code = ""
    @State private var isWrong = false
    @State private var isTaken = false

    var body: some View {
        HeraCard {
            DisclosureGroup(isExpanded: $isOpen) {
                VStack(alignment: .leading, spacing: Space.medium) {
                    StartText(tr("With the same Apple Account and iCloud Keychain both devices know each other already. Otherwise the iPhone shows a code under Link to your Mac. Type it in here.",
                                 "Mit demselben Apple-Account und iCloud-Schlüsselbund kennen sich beide Geräte schon. Sonst zeigt das iPhone unter „Verbindung zum Mac“ einen Code. Gib ihn hier ein."))
                    HStack(spacing: Space.small) {
                        TextField(tr("Code of the iPhone", "Code des iPhones"), text: $code)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .onSubmit(use)
                            .onChange(of: code) { isWrong = false }
                        Button(tr("Use", "Übernehmen"), action: use).disabled(code.isEmpty)
                    }
                    if isWrong { message("exclamationmark.circle", tr("That isn't a whole code. It has eight groups of four letters.", "Das ist kein ganzer Code. Er hat acht Gruppen mit je vier Zeichen."), Palette.worse) }
                    if isTaken { message("checkmark.circle", tr("Taken over. Both devices use the same code now.", "Übernommen. Beide Geräte nutzen jetzt denselben Code."), Palette.better) }
                }
                .padding(.top, Space.medium)
            } label: {
                Text(tr("The devices don't find each other", "Die Geräte finden sich nicht")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .tint(Palette.accent)
        }
        .animation(.snappy, value: isWrong)
        .animation(.snappy, value: isTaken)
    }

    private func message(_ symbol: String, _ text: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol).font(.footnote).foregroundStyle(tint).fixedSize(horizontal: false, vertical: true)
    }

    private func use() {
        guard !code.isEmpty else { return }
        isTaken = link.use(code: code)
        isWrong = !isTaken
        if isTaken { code = "" }
    }
}

private extension View {
    func linkButton() -> some View { buttonStyle(.hera).controlSize(.large) }
}
