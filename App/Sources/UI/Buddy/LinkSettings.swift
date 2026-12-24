import SwiftUI
import BinisoftKit
import HeraCore

/// The row in Settings: is the link on, and when was the last transfer.
struct LinkStateLabel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsLabel(title: PlatformInfo.isMac ? tr("Link to your iPhone", "Verbindung zum iPhone") : tr("Link to your Mac", "Verbindung zum Mac"),
                      symbol: "laptopcomputer.and.iphone", tint: Palette.info, note: note)
    }

    private var note: String {
        guard let link = app.macLink else { return tr("Not in the demo", "Nicht in der Demo") }
        guard link.isOn else { return tr("Off", "Aus") }
        if case .failed = link.state { return tr("Interrupted", "Unterbrochen") }
        return link.lastTransfer.map { tr("Last transfer: \($0.settingsText)", "Letzte Übertragung: \($0.settingsText)") } ?? tr("On, no transfer yet", "An, noch keine Übertragung")
    }
}

/// The row in Settings that leads to the people somebody shares with.
extension SettingsLabel {
    @MainActor static func circle(_ app: AppModel) -> SettingsLabel {
        let count = app.circle.friends.count
        let note = !app.circle.canSend && app.circle.isByHand && !app.circle.isDemo ? tr("On your iPhone", "Auf deinem iPhone")
            : count == 0 ? tr("Off", "Aus") : count == 1 ? tr("1 person", "1 Person") : tr("\(count) people", "\(count) Personen")
        return SettingsLabel(title: tr("Share with others", "Mit anderen teilen"), symbol: "person.2.fill", tint: ScoreKind.sleep.ink, note: note)
    }
}

/// Settings → Link to your Mac: on or off, what is happening, and the code for people without iCloud Keychain.
struct LinkSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsForm(title: PlatformInfo.isMac ? tr("Link to your iPhone", "Verbindung zum iPhone") : tr("Link to your Mac", "Verbindung zum Mac")) {
            if let link = app.macLink {
                switching(link)
                if link.isOn {
                    LinkStateSection(link: link)
                    LinkCodeSection(link: link)
                }
                LinkStepsSection(isOn: link.isOn)
            } else {
                Section {
                    EmptyHint(hera: .explaining, symbol: "laptopcomputer.and.iphone", title: tr("Not in the demo", "Nicht in der Demo"),
                              message: tr("In your own Hera, the iPhone sends its numbers to your Mac here.", "In deiner eigenen Hera schickt das iPhone hier seine Zahlen an deinen Mac."))
                }
            }
        }
        .animation(.snappy, value: app.macLink?.isOn)
        .animation(.snappy, value: app.macLink?.state)
        .task(id: app.macLink?.isOn) { await keepLooking() }
    }

    /// iPhone: a search ends after a while to save the battery. As long as this page is open the next one follows, until something arrived.
    private func keepLooking() async {
        guard !PlatformInfo.isMac, let link = app.macLink, link.isOn else { return }
        let opened = Date()
        while !Task.isCancelled, link.lastTransfer ?? .distantPast < opened {
            link.start()
            try? await Task.sleep(for: .seconds(25))
        }
    }

    private func switching(_ link: MacLink) -> some View {
        Section {
            Toggle(isOn: Binding { link.isOn } set: { link.setOn($0) }) {
                SettingsTitle(PlatformInfo.isMac ? tr("Receive from the iPhone", "Vom iPhone empfangen") : tr("Send to the Mac", "An den Mac schicken"))
            }
        } footer: {
            SettingsFooter(tr("Straight from device to device in your own Wi-Fi, encrypted, without a server. Health data never goes through iCloud.",
                              "Direkt von Gerät zu Gerät in deinem eigenen WLAN, verschlüsselt und ohne Server. Gesundheitsdaten gehen nie über iCloud."))
        }
    }
}

private struct LinkStateSection: View {
    let link: MacLink

    var body: some View {
        Section {
            state
            if let partner = link.partner { SettingsValueRow(title: tr("Connected with", "Verbunden mit"), value: partner) }
            SettingsValueRow(title: tr("Last transfer", "Letzte Übertragung"), value: link.lastTransfer?.settingsText ?? tr("None yet", "Noch keine"))
            if !PlatformInfo.isMac {
                Button {
                    // A search that gave up is still kept for a moment; stopping clears it.
                    link.stop()
                    link.start()
                } label: { SettingsActionLabel(tr("Look for the Mac now", "Mac jetzt suchen"), symbol: "magnifyingglass") }
                    .disabled(link.state == .working)
            }
        }
    }

    @ViewBuilder private var state: some View {
        switch link.state {
        case .off:
            SettingsLabel(title: tr("Off", "Aus"), symbol: "circle.slash", tint: Palette.label)
        case .waiting:
            SettingsLabel(title: tr("Ready", "Bereit"), symbol: "checkmark.circle.fill", tint: Palette.better, note: waiting)
        case .working:
            HStack(spacing: Space.medium) {
                ProgressView().controlSize(.small).frame(width: 30)
                Text(tr("Transferring …", "Überträgt …")).foregroundStyle(Palette.body)
            }
            .frame(minHeight: 34)
        case .failed(let reason):
            SettingsLabel(title: tr("Interrupted", "Unterbrochen"), symbol: "exclamationmark.triangle.fill", tint: Palette.worse, note: reason)
        }
    }

    private var waiting: String {
        PlatformInfo.isMac
            ? tr("New numbers arrive when you open Hera on your iPhone.", "Neue Zahlen kommen, sobald du Hera am iPhone öffnest.")
            : tr("As soon as Hera is open on your Mac in the same Wi-Fi, the numbers go over.", "Sobald Hera auf deinem Mac im selben WLAN offen ist, gehen die Zahlen hinüber.")
    }
}

/// Needed only when iCloud Keychain is off, because otherwise both devices already share the key.
private struct LinkCodeSection: View {
    let link: MacLink

    @State private var isShown = false
    @State private var typed = ""
    @State private var isWrong = false
    @State private var isTaken = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isShown) {
                Text(verbatim: link.key.code)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .privacySensitive()
                // In one row with the code: only a tap on the words copies.
                CopyRow(title: tr("Copy code", "Code kopieren"), text: link.key.code).buttonStyle(.borderless).padding(.vertical, Space.small)
            } label: {
                SettingsLabel(title: tr("Show the code of this device", "Code dieses Geräts zeigen"), symbol: "key.fill", tint: Palette.label)
            }
            .disclosureGroupStyle(QuietDisclosureStyle())
            HStack(spacing: Space.small) {
                field
                Button(tr("Use", "Übernehmen")) { use() }.disabled(typed.isEmpty)
            }
            .frame(minHeight: 34)
            if isWrong {
                Text(tr("That isn't a whole code. It has eight groups of four letters.", "Das ist kein ganzer Code. Er hat acht Gruppen mit je vier Zeichen."))
                    .font(.footnote)
                    .foregroundStyle(Palette.worse)
            }
            if isTaken {
                Label(tr("Taken over. Both devices now use the same code.", "Übernommen. Beide Geräte nutzen jetzt denselben Code."), systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.better)
            }
        } header: {
            SettingsHeader(tr("Only without iCloud Keychain", "Nur ohne iCloud-Schlüsselbund"))
        } footer: {
            SettingsFooter(tr("With the same Apple Account and iCloud Keychain the devices find each other by themselves. Otherwise show the code on one device and type it in on the other. Don't give it to anyone.",
                              "Mit demselben Apple-Account und iCloud-Schlüsselbund finden sich die Geräte von selbst. Sonst zeig den Code auf einem Gerät und gib ihn am anderen ein. Gib ihn an niemanden weiter."))
        }
        .animation(.snappy, value: isWrong)
        .sensoryFeedback(.success, trigger: isTaken) { _, new in new }
    }

    private var field: some View {
        TextField(tr("Code of the other device", "Code des anderen Geräts"), text: $typed, prompt: Text(tr("Code of the other device", "Code des anderen Geräts")).foregroundStyle(Palette.axis))
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(Palette.text)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.characters)
            #endif
            .onSubmit { use() }
            .onChange(of: typed) {
                isWrong = false
                if !typed.isEmpty { isTaken = false }
            }
    }

    private func use() {
        guard !typed.isEmpty else { return }
        guard link.use(code: typed) else {
            isWrong = true
            return
        }
        typed = ""
        isTaken = true
        isShown = false
    }
}

private struct LinkStepsSection: View {
    let isOn: Bool

    var body: some View {
        Section {
            step(1, tr("Install Hera on your Mac and open it.", "Installiere Hera auf deinem Mac und öffne die App."))
            step(2, tr("Switch the link on here and on the other device.", "Schalte die Verbindung hier und am anderen Gerät ein."))
            step(3, tr("Both devices need the same Wi-Fi. If your iPhone asks for the local network, allow it.", "Beide Geräte brauchen dasselbe WLAN. Fragt dein iPhone nach dem lokalen Netzwerk, erlaub es."))
            step(4, tr("Open Hera on the iPhone. The first transfer takes a moment, later ones only seconds.", "Öffne Hera am iPhone. Die erste Übertragung dauert ein wenig, jede weitere nur Sekunden."))
        } header: {
            SettingsHeader(isOn ? tr("If nothing arrives", "Wenn nichts ankommt") : tr("How it works", "So geht es"))
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Text(verbatim: "\(number)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text).frame(minWidth: 18)
            Text(text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
