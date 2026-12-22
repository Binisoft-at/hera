import SwiftUI
import BinisoftKit
import HeraCore

/// Language and appearance. Both change at once, in the whole app.
struct AppLookSection: View {
    @Environment(AppModel.self) private var app
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.standard
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue

    var body: some View {
        Section {
            Picker(selection: choice) {
                ForEach(AppLanguage.allCases) { language in Text(language.title).tag(language) }
            } label: { SettingsLabel(title: tr("Language", "Sprache"), symbol: "globe", tint: Palette.info) }
            Picker(selection: $appearance) {
                ForEach(Appearance.allCases) { appearance in Text(name(appearance)).tag(appearance.rawValue) }
            } label: { SettingsLabel(title: tr("Appearance", "Erscheinungsbild"), symbol: "circle.lefthalf.filled", tint: Palette.label) }
        } header: {
            Text(verbatim: "App")
        } footer: {
            SettingsFooter(tr("The language changes right away. A few buttons of the system follow the next time you open Hera.",
                              "Die Sprache wechselt sofort. Ein paar Knöpfe des Systems folgen, wenn du Hera das nächste Mal öffnest."))
        }
    }

    private func name(_ appearance: Appearance) -> String {
        switch appearance {
        case .system: tr("Like the device", "Wie das Gerät")
        case .light: tr("Light", "Hell")
        case .dark: tr("Dark", "Dunkel")
        }
    }

    private var choice: Binding<AppLanguage> {
        Binding { language } set: { new in
            guard new != language else { return }
            SystemLanguage.follow(new)
            // The app draws itself again as soon as the choice is stored, so the texts have to be right before that.
            let device = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
            HeraLanguage.apply(new, preferred: device)
            language = new
            // Built-in programs and questions carry their texts with them.
            app.store.reload()
            app.store.save(.display)
        }
    }
}
