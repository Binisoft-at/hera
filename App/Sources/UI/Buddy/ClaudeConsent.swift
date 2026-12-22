import SwiftUI
import HeraCore

/// What the person reads before anything may leave the device: what is sent, to whom, how long it is kept and who pays.
/// It comes back when something changes that the last yes didn't cover.
struct ClaudeConsentSections: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var model: ClaudeModel { ClaudeModel.known(app.buddy.settings.cloudModelID) ?? .standard }
    private var hides: Bool { app.buddy.settings.hidesHealthDataFromCloud }
    /// Claude was on, and the person changed the model or what is held back.
    private var isRenewal: Bool { app.buddy.settings.usesCloud }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    BuddyFace(mood: .speaking, size: 52)
                    Text(HeraCloud.consentTitle()).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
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
        ClaudeModelSection()
        HoldBackSection()
        Section {
            NavigationLink { SentDataView() } label: {
                SettingsLabel(title: tr("What Claude would get", "Was Claude bekommen würde"), symbol: "eye", tint: Palette.info)
            }
        }
        buttons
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
        Section {
            Button { agree() } label: {
                Text(tr("Allow", "Erlauben")).fontWeight(.semibold).foregroundStyle(canAgree ? Palette.card : Palette.label).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(!canAgree)
            Button { decline() } label: {
                Text(tr("Not now", "Nicht jetzt")).frame(maxWidth: .infinity, minHeight: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.accent)
        }
        .listRowBackground(Color.clear)
    }

    private var canAgree: Bool { BuddyCenter.allowsCloud && !app.buddy.isDemo }

    private func agree() {
        app.buddy.settings.cloudModelID = model.id
        withAnimation(.snappy) { app.buddy.agreeToCloud() }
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
