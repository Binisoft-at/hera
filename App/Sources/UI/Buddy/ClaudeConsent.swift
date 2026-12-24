import SwiftUI
import HeraCore

/// What the person reads before anything may leave the device: what is sent, to whom, how long it is kept, who pays, and below that
/// every value a question would take along right now. It comes back when something changes that the last yes didn't cover.
struct ClaudeConsentView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var report: SentReport?

    private var model: ClaudeModel { app.buddy.model(app.buddy.settings.cloudModelID) }
    private var hides: Bool { app.buddy.settings.hidesHealthDataFromCloud }
    /// Claude was on, and the person changed the model or what is held back.
    private var isRenewal: Bool { app.buddy.settings.usesCloud }
    /// Why Hera asks once more.
    private var renewal: String {
        guard app.buddy.settings.hasOlderConsent else { return tr("You changed something, so I ask again.", "Du hast etwas geändert, darum frage ich noch einmal.") }
        return hides ? tr("This text has changed with the update, so I ask again.", "Dieser Text hat sich mit dem Update geändert, darum frage ich noch einmal.")
            : tr("New: when you go on in a chat, its last questions and answers go along again. So I ask again.",
                 "Neu: Fragst du in einem Chat weiter, gehen seine letzten Fragen und Antworten noch einmal mit. Darum frage ich noch einmal.")
    }

    var body: some View {
        SettingsForm(title: tr("Agree", "Zustimmen")) {
            Section { question }
            HoldBackSection()
            if let report {
                SentValuesSection(title: tr("What Claude would get now", "Was Claude jetzt bekommen würde"), report: report)
            } else {
                Section {
                    EmptyHint(symbol: "tray", title: tr("Nothing to send yet", "Noch nichts zu senden"),
                              message: tr("Hera has no numbers for today yet. A question would go out without any.",
                                          "Hera hat für heute noch keine Werte. Eine Frage ginge ohne Werte hinaus."))
                }
            }
        }
        // A bar, not an inset: the list fades out behind it instead of running through the buttons.
        .safeAreaBar(edge: .bottom, spacing: 0) { buttons.barGround() }
        .task(id: [hides, app.moment != nil]) { report = app.buddy.report("") }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                BuddyFigure(mood: .explaining, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(HeraCloud.consentTitle()).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(model.id.isEmpty ? tr("No model yet. Test your key first.", "Noch kein Modell. Teste zuerst deinen Schlüssel.") : tr("Model: \(model.name)", "Modell: \(model.name)"))
                        .font(.footnote)
                        .foregroundStyle(Palette.label)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if isRenewal {
                Text(renewal)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.worse)
            }
            let paragraphs = HeraCloud.consentText(hidesHealthData: hides)
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in row(symbol(paragraphs.count - index), paragraph) }
            if let url = ClaudeConsole.retention {
                Link(destination: url) { Label(tr("How long Anthropic keeps what", "Wie lange Anthropic was behält"), systemImage: "arrow.up.right.square").frame(minHeight: 44).contentShape(.rect) }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.vertical, Space.small)
    }

    /// The last three are always: what is never sent, how long it is kept, who pays. Before them stands what is sent.
    private func symbol(_ fromEnd: Int) -> String {
        switch fromEnd {
        case 1: "creditcard"
        case 2: "clock.arrow.circlepath"
        case 3: "person.crop.circle.badge.xmark"
        default: "paperplane"
        }
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol).foregroundStyle(Palette.label).frame(width: 24).accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }

    private var buttons: some View {
        VStack(spacing: 0) {
            Button(tr("Let Claude answer", "Claude antworten lassen")) { agree() }
                .buttonStyle(HeraButtonStyle(isMain: true, isWide: true))
                .controlSize(.large)
                .frame(maxWidth: 420)
                .disabled(!canAgree)
            Button { decline() } label: {
                Text(tr("Not now", "Nicht jetzt")).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.accent)
        }
        .padding(.horizontal, Space.page)
        .padding(.top, Space.medium)
        .frame(maxWidth: .infinity)
    }

    private var canAgree: Bool { BuddyCenter.allowsCloud && !app.buddy.isDemo && !model.id.isEmpty }

    private func agree() {
        app.buddy.agreeToCloud()
        dismiss()
    }

    /// "Not now" also ends an older yes. The key stays, so nothing has to be pasted again.
    private func decline() {
        if isRenewal { app.buddy.turnCloudOff(deletesKey: false) }
        dismiss()
    }
}

/// The models of the person's own account. The app knows none by itself, so nothing here gets old.
struct ClaudeModelSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            if models.isEmpty {
                Text(tr("The models of your account appear here once your key works.", "Hier erscheinen die Modelle deines Kontos, sobald dein Schlüssel funktioniert."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
            }
            ForEach(models) { model in
                Button { withAnimation(.snappy) { app.buddy.settings.cloudModelID = model.id } } label: { row(model) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen(model) ? .isSelected : [])
            }
        } header: {
            SettingsHeader(tr("Model", "Modell"))
        } footer: {
            SettingsFooter(tr("The list comes from your account, the newest model on top. What each one costs is in the Claude Console.",
                              "Die Liste kommt aus deinem Konto, das neueste Modell steht oben. Was jedes kostet, steht in der Claude Console."))
        }
        .sensoryFeedback(.selection, trigger: app.buddy.settings.cloudModelID)
    }

    private var listed: [ClaudeModel] { app.buddy.models?.models ?? [] }

    /// The chosen one stays chosen, also when the list doesn't have it any more.
    private var models: [ClaudeModel] {
        let chosen = app.buddy.settings.cloudModelID
        return chosen.isEmpty || listed.contains { $0.id == chosen } ? listed : [ClaudeModel(id: chosen)] + listed
    }

    private func isChosen(_ model: ClaudeModel) -> Bool { app.buddy.settings.cloudModelID == model.id }

    private func note(_ model: ClaudeModel) -> String? {
        if !listed.isEmpty, !listed.contains(where: { $0.id == model.id }) { return tr("Not in the list of your account any more", "Nicht mehr in der Liste deines Kontos") }
        return model.retiresOn.map { day in
            let day = HeraFormat.day(day, withYear: true)
            return tr("Available until \(day)", "Verfügbar bis \(day)")
        }
    }

    private func row(_ model: ClaudeModel) -> some View {
        HStack(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: model.name).foregroundStyle(Palette.text)
                if let note = note(model) { Text(note).font(.footnote).foregroundStyle(Palette.label) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            Image(systemName: isChosen(model) ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isChosen(model) ? Palette.accent : Palette.control)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 34)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// "Gesundheitswerte zurückhalten".
struct HoldBackSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            Toggle(isOn: hides) { SettingsTitle(tr("Hold back health values", "Gesundheitswerte zurückhalten")) }
        } footer: {
            SettingsFooter(tr("Claude then only gets your question and the names of your journal questions, no answers and no numbers. What comes back is more general.",
                              "Claude bekommt dann nur deine Frage und die Namen deiner Journal-Fragen, keine Antworten und keine Werte. Was zurückkommt, ist allgemeiner."))
        }
    }

    private var hides: Binding<Bool> {
        Binding { app.buddy.settings.hidesHealthDataFromCloud } set: { isOn in
            withAnimation(.snappy) { app.buddy.settings.hidesHealthDataFromCloud = isOn }
        }
    }
}
