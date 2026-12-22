import SwiftUI
import HeraCore

/// What the person reads before anything may leave the device: what is sent, to whom, how long it is kept, who pays, and below that
/// every value a question would take along right now. It comes back when something changes that the last yes didn't cover.
struct ClaudeConsentView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var report: SentReport?

    private var model: ClaudeModel { ClaudeModel.known(app.buddy.settings.cloudModelID) ?? .standard }
    private var hides: Bool { app.buddy.settings.hidesHealthDataFromCloud }
    /// Claude was on, and the person changed the model or what is held back.
    private var isRenewal: Bool { app.buddy.settings.usesCloud }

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
        .safeAreaBar(edge: .bottom, spacing: 0) { buttons }
        .task(id: [hides, app.moment != nil]) { report = app.buddy.report("") }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                BuddyFigure(mood: .explaining, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(HeraCloud.consentTitle()).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Model: \(model.name)", "Modell: \(model.name)")).font(.footnote).foregroundStyle(Palette.label)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if isRenewal {
                Text(tr("You changed something, so I ask again.", "Du hast etwas geändert, darum frage ich noch einmal."))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.worse)
            }
            ForEach(Array(HeraCloud.consentText(model: model, hidesHealthData: hides).enumerated()), id: \.offset) { index, paragraph in
                row(symbol(index), paragraph)
            }
        }
        .padding(.vertical, Space.small)
    }

    /// The paragraphs come in this order: what is sent, what never is, how long it is kept, who pays.
    private func symbol(_ index: Int) -> String {
        switch index {
        case 0: "paperplane"
        case 1: "person.crop.circle.badge.xmark"
        case 2: "clock.arrow.circlepath"
        default: "creditcard"
        }
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 24).accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }

    private var buttons: some View {
        VStack(spacing: 0) {
            Button { agree() } label: {
                Text(tr("Allow", "Erlauben"))
                    .font(.headline)
                    .foregroundStyle(canAgree ? Palette.card : Palette.label)
                    .frame(maxWidth: 420, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Palette.accent)
            .disabled(!canAgree)
            Button { decline() } label: {
                Text(tr("Not now", "Nicht jetzt")).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.accent)
        }
        .padding(.horizontal, Space.large)
        .padding(.top, Space.medium)
        .frame(maxWidth: .infinity)
    }

    private var canAgree: Bool { BuddyCenter.allowsCloud && !app.buddy.isDemo }

    private func agree() {
        app.buddy.settings.cloudModelID = model.id
        app.buddy.agreeToCloud()
        dismiss()
    }

    /// "Not now" also ends an older yes. The key stays, so nothing has to be pasted again.
    private func decline() {
        if isRenewal { app.buddy.turnCloudOff(deletesKey: false) }
        dismiss()
    }
}

/// The models with everything that matters for the choice.
struct ClaudeModelSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            ForEach(ClaudeModel.all) { model in
                Button { withAnimation(.snappy) { app.buddy.settings.cloudModelID = model.id } } label: { row(model) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen(model) ? .isSelected : [])
            }
        } header: {
            Text(tr("Model", "Modell"))
        } footer: {
            SettingsFooter(tr("Prices in dollars for a million text pieces, read and written. A piece is a bit shorter than a word. A question with its answer usually costs a few cents or less.",
                              "Preise in Dollar für eine Million Textstücke, gelesen und geschrieben. Ein Stück ist etwas kürzer als ein Wort. Eine Frage samt Antwort kostet meist wenige Cent oder weniger."))
        }
        .sensoryFeedback(.selection, trigger: app.buddy.settings.cloudModelID)
    }

    private func isChosen(_ model: ClaudeModel) -> Bool { app.buddy.settings.cloudModelID == model.id }

    private func row(_ model: ClaudeModel) -> some View {
        HStack(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.name).foregroundStyle(Palette.text)
                Text(model.summary.text).font(.footnote).foregroundStyle(Palette.label)
                Text(price(model)).font(.footnote.weight(.medium)).foregroundStyle(Palette.body).monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            Image(systemName: isChosen(model) ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isChosen(model) ? Palette.accent : Palette.track)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func price(_ model: ClaudeModel) -> String {
        let input = ClaudeSpending.text(dollars: model.prices.input), output = ClaudeSpending.text(dollars: model.prices.output)
        return tr("\(input) read · \(output) written", "\(input) gelesen · \(output) geschrieben")
    }
}

/// "Gesundheitswerte zurückhalten".
struct HoldBackSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            Toggle(tr("Hold back health values", "Gesundheitswerte zurückhalten"), isOn: hides)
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
