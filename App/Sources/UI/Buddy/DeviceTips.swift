import SwiftUI
import BinisoftKit
import HeraCore
#if os(iOS)
import WatchConnectivity
#endif

/// Settings → Watch and widgets: what there is and how to put it on.
struct DeviceTipsView: View {
    @State private var watch = WatchPairing.unknown

    /// What the iPhone knows about the watch.
    private enum WatchPairing { case unknown, none, withoutHera, ready }

    var body: some View {
        SettingsForm(title: tr("Watch and widgets", "Uhr und Widgets")) {
            watchSection
            Section {
                tip("square.grid.2x2.fill", tr("On the Home Screen", "Auf dem Home-Bildschirm"),
                    tr("Hold an empty spot, tap Edit, then Add Widget, and search for Hera.", "Halte eine freie Stelle gedrückt, tipp auf „Bearbeiten“, dann auf „Widget hinzufügen“ und such\u{00A0}Hera."))
                tip("lock.iphone", tr("On the lock screen", "Auf dem Sperrbildschirm"),
                    tr("Hold the lock screen, tap Customise and then the field under the time.", "Halte den Sperrbildschirm gedrückt, tipp auf „Anpassen“ und dann auf das Feld unter der\u{00A0}Uhrzeit."))
                tip("slider.horizontal.3", tr("Another score", "Ein anderer Score"),
                    tr("Hold a widget with a single score and choose Edit Widget.", "Halte ein Widget mit einem einzelnen Score gedrückt und wähl „Widget\u{00A0}bearbeiten“."))
            } header: {
                SettingsHeader(tr("Widgets on the iPhone", "Widgets am iPhone"))
            } footer: {
                SettingsFooter(tr("Widgets show the state from the last time Hera calculated. On a locked iPhone, iOS can hide the numbers.",
                                  "Widgets zeigen den Stand der letzten Berechnung. Auf dem gesperrten iPhone kann iOS die Zahlen verbergen."))
            }
        }
        .task { watch = pairing() }
    }

    // MARK: Watch

    private var watchSection: some View {
        Section {
            if let state { state }
            tip("applewatch", tr("Install Hera", "Hera installieren"),
                tr("Open the Watch app on the iPhone, scroll to Hera and tap Install.", "Öffne die Watch-App am iPhone, scroll zu Hera und tipp auf „Installieren“."))
            tip("circle.grid.cross", tr("Scores on the watch face", "Scores am Zifferblatt"),
                tr("Hold the watch face, tap Edit and choose Hera for a complication.", "Halte das Zifferblatt gedrückt, tipp auf „Bearbeiten“ und wähl Hera als\u{00A0}Komplikation."))
            tip("moon.zzz", tr("Your night right after waking", "Die Nacht gleich nach dem Aufwachen"),
                tr("Put Hera on the watch face, open her once on the watch and tap “\(LocalText.nightOnWatch.en)” at the top.",
                   "Leg Hera aufs Zifferblatt, öffne sie einmal auf der Uhr und tipp ganz oben auf „\(LocalText.nightOnWatch.de)“."))
            tip("rectangle.stack", tr("In the Smart Stack", "Im Smart-Stapel"),
                tr("Turn the crown on the watch face, scroll down and tap Edit.", "Dreh am Zifferblatt die Krone, scroll nach unten und tipp auf „Bearbeiten“."))
        } header: {
            SettingsHeader("Apple Watch")
        } footer: {
            SettingsFooter(tr("On the watch you see your scores, answer the first questions of the day, tick off your plan and breathe with Hera.",
                              "Auf der Uhr siehst du deine Scores, beantwortest die ersten Fragen des Tages, hakst deinen Plan ab und atmest mit Hera."))
        }
    }

    private var state: SettingsLabel? {
        switch watch {
        case .unknown: nil
        case .none: SettingsLabel(title: tr("No watch paired", "Keine Uhr gekoppelt"), symbol: "applewatch.slash", tint: Palette.label)
        case .withoutHera: SettingsLabel(title: tr("Hera isn't on your watch yet", "Hera ist noch nicht auf deiner Uhr"), symbol: "applewatch", tint: Palette.worse)
        case .ready: SettingsLabel(title: tr("Hera is on your watch", "Hera ist auf deiner Uhr"), symbol: "checkmark.circle.fill", tint: Palette.better)
        }
    }

    private func pairing() -> WatchPairing {
        #if os(iOS)
        // Before the session is active these answers aren't true. In a demo it never becomes active.
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return .unknown }
        guard WCSession.default.isPaired else { return .none }
        return WCSession.default.isWatchAppInstalled ? .ready : .withoutHera
        #else
        return .unknown
        #endif
    }

    private func tip(_ symbol: String, _ title: String, _ text: String) -> some View {
        SettingsLabel(title: title, symbol: symbol, tint: Palette.info, note: text)
    }
}
