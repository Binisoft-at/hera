import SwiftUI
import HeraCore

/// What works with an iPhone alone, for somebody who has no watch. Until it is closed, then never again.
struct PhoneOnlyCard: View {
    @Environment(AppModel.self) private var app
    @AppStorage("hera.phoneOnly.hidden") private var isHidden = false

    private var isShown: Bool {
        !isHidden && !app.health.isMirror && HealthReach(series: app.health.series, today: DayKey(Date())).isPhoneOnly
    }

    var body: some View {
        if isShown {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(alignment: .top, spacing: Space.medium) {
                        SymbolBadge(symbol: "iphone", tint: Palette.info, size: 36)
                        Text(tr("A lot works without a watch", "Ohne Uhr geht auch viel"))
                            .font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true).frame(minHeight: 36)
                        Spacer(minLength: 0)
                        Button { withAnimation(.snappy) { isHidden = true } } label: {
                            Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Close", "Schließen"))
                        // Easy to hit, and its cross still ends where the words do.
                        .padding(.top, -4)
                        .padding(.trailing, -Space.medium)
                    }
                    Text(tr("I estimate Strain from steps and workouts, and you enter your night yourself. Journal, food, lab values and programs work as always. Recovery and Stress need a pulse, for example from a watch or a ring.",
                            "Belastung schätze ich aus Schritten und Trainings, deine Nacht trägst du selbst ein. Journal, Essen, Laborwerte und Programme gehen wie immer. Erholung und Stress brauchen einen Puls, zum Beispiel von Uhr oder Ring."))
                        .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    if let record = app.health.record(app.day), record.night == nil, record.isNightRunning != true {
                        Button(tr("Enter the night", "Nacht eintragen")) { app.open(.sleepNote(app.day)) }.buttonStyle(.hera)
                    }
                }
            }
            .transition(.opacity)
        }
    }
}
