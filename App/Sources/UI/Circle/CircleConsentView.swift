import SwiftUI
import HeraCore

/// Lets a page about sharing in only when the person is old enough and has said yes.
struct CircleGate<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(AppModel.self) private var app

    var body: some View {
        if CirclePhoneHint.isNeeded(app) {
            HeraPage(topOnMac: Space.large) { CirclePhoneHint() }
        } else if let age = app.store.person.profile.age(on: DayKey(Date())), age < CircleLink.youngest {
            HeraPage(topOnMac: Space.large) {
                HeraCard {
                    EmptyHint(hera: .idle, symbol: "person.2.fill", title: tr("Sharing starts at \(CircleLink.youngest)", "Teilen geht ab \(CircleLink.youngest)"),
                              message: tr("Until then, Hera is just for you.", "Bis dahin ist Hera nur für dich da."))
                }
            }
        } else if app.circle.hasConsent {
            content
        } else {
            CircleConsentView()
        }
    }
}

/// What the person reads before the first number may go to somebody else. It comes back when these sentences change.
struct CircleConsentView: View {
    @Environment(AppModel.self) private var app
    @State private var wants = false
    @State private var isOldEnough = false

    private var knowsAge: Bool { app.store.person.profile.birthDay != nil }

    var body: some View {
        SettingsForm(title: tr("Before you share", "Bevor du teilst")) {
            Section {
                VStack(alignment: .leading, spacing: Space.large) {
                    ForEach(CircleTexts.consent(relay: !app.circle.isByHand)) { point in
                        HStack(alignment: .top, spacing: Space.medium) {
                            SymbolBadge(symbol: point.symbol)
                            Text(point.text.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true).frame(minHeight: 32)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, Space.small)
            }
            Section {
                Toggle(isOn: $wants) {
                    SettingsTitle(tr("I want to show health numbers I choose to people I choose.", "Ich möchte ausgewählte Gesundheitswerte Menschen zeigen, die ich auswähle."))
                }
                if !knowsAge { Toggle(isOn: $isOldEnough) { SettingsTitle(tr("I'm at least \(CircleLink.youngest).", "Ich bin mindestens \(CircleLink.youngest).")) } }
            } footer: {
                Link(tr("Privacy", "Datenschutz"), destination: HeraLinks.privacy).font(.footnote.weight(.medium)).tint(Palette.accent).frame(minHeight: 44)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            CircleBottomButton(title: tr("Continue", "Weiter"), isEnabled: wants && (knowsAge || isOldEnough)) { withAnimation(.snappy) { app.circle.agree() } }
                .barGround()
        }
    }
}
