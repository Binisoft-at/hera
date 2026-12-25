import SwiftUI
import HeraCore

/// Lets a page about sharing in only when the person is old enough and has said yes.
struct CircleGate<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(AppModel.self) private var app

    var body: some View {
        if let age = app.store.person.profile.age(on: DayKey(Date())), age < CircleLink.youngest {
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

/// With a relay numbers come and go by themselves, and that needs a yes on every device. Stands where somebody looks for the numbers.
struct CircleConsentCard: View {
    /// One row, for Home.
    var isRow = false

    @Environment(AppModel.self) private var app
    @State private var isAsking = false

    private var title: String { tr("Your yes is still missing", "Dein Ja fehlt noch") }

    var body: some View {
        Group {
            if isRow { row } else { card }
        }
        .sheet(isPresented: $isAsking) { CircleConsentSheet().environment(app).tint(Palette.accent) }
    }

    private var card: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(title).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Text(tr("Hera sends and fetches these numbers by herself. Read how, then agree. Until then no numbers go out or come in on this device.",
                        "Hera schickt und holt diese Werte von selbst. Lies kurz, wie, und stimm zu. Bis dahin gehen auf diesem Gerät keine Werte hinaus und keine herein."))
                    .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                Button(tr("Read and agree", "Lesen und zustimmen")) { isAsking = true }.buttonStyle(HeraButtonStyle(isMain: true, isWide: true)).controlSize(.large)
            }
        }
    }

    private var row: some View {
        RowCard {
            Button { isAsking = true } label: {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "hand.raised.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline).foregroundStyle(Palette.text)
                        Text(tr("Until then no numbers go out or come in here.", "Bis dahin gehen hier keine Werte hinaus und keine herein.")).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.small)
                    OpensPage()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct CircleConsentSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // After the yes there is nothing left to ask.
            CircleGate { Color.clear.onAppear { dismiss() } }
                .sheetTitleColour()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() } }
                }
        }
        .sheetFrame(minWidth: 500, minHeight: 640)
        .sheetEdgeColour()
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
