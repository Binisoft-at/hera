import SwiftUI
import BinisoftKit
import HeraCore

extension Date {
    /// "Heute, 08:12" or "12. Dezember, 08:12".
    var settingsText: String {
        "\(HeraFormat.relativeDay(DayKey(self), today: DayKey(Date()))), \(ClockTime(self).text)"
    }
}

/// The row in Settings: what Apple Health is doing right now.
struct HealthStateLabel: View {
    @Environment(AppModel.self) private var app

    var body: some View { SettingsLabel(title: "Apple Health", symbol: "heart.fill", tint: ScoreKind.recovery.ink, note: note) }

    private var note: String {
        if app.health.isDemo { return tr("Made-up values", "Erfundene Werte") }
        #if os(iOS)
        return app.health.sync?.stateText ?? tr("Not available", "Nicht verfügbar")
        #else
        return tr("Comes from your iPhone", "Kommt von deinem iPhone")
        #endif
    }
}

#if os(iOS)
extension HealthSync {
    var stateText: String {
        switch phase {
        case .unavailable: tr("Not available on this device", "Auf diesem Gerät nicht verfügbar")
        case .notAsked: tr("Not connected yet", "Noch nicht verbunden")
        case .readingNew: tr("Reading new values …", "Liest neue Werte …")
        case .readingHistory(let done, let total): tr("Reading your past: day \(done) of \(total)", "Liest deine Vergangenheit: Tag \(done) von \(total)")
        case .waitingForUnlock: tr("Waits until your iPhone is unlocked", "Wartet, bis dein iPhone entsperrt ist")
        case .idle: lastRead.map { tr("Last read: \($0.settingsText)", "Zuletzt gelesen: \($0.settingsText)") } ?? tr("Connected", "Verbunden")
        }
    }
}
#endif

/// Settings → Apple Health: state, how far back Hera has read, reading again, and what is read and why.
struct HealthSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var asksToStartOver = false
    @State private var isMissingAccess = false

    var body: some View {
        SettingsForm(title: "Apple Health") {
            #if os(iOS)
            if let sync = app.health.sync { connected(sync) } else { demo }
            #else
            if app.health.isDemo { demo } else { onTheMac }
            #endif
            calculation
            WhatIsReadSection()
        }
        #if os(iOS)
        .task { isMissingAccess = await app.health.sync?.needsNewPermission() ?? false }
        .confirmationDialog(tr("Read everything again?", "Alles neu lesen?"), isPresented: $asksToStartOver, titleVisibility: .visible) {
            Button(tr("Read again", "Neu lesen")) { Task { await app.health.sync?.startOver() } }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("Hera reads your whole history again and calculates every day once more. With many years this takes a few minutes. Keep Hera open.",
                    "Hera liest deinen ganzen Verlauf neu und rechnet jeden Tag noch einmal. Bei vielen Jahren dauert das ein paar Minuten. Lass Hera dabei offen."))
        }
        #endif
    }

    private var demo: some View {
        Section {
            SettingsLabel(title: tr("This is a demo", "Das ist eine Demo"), symbol: "info.circle", tint: Palette.info,
                          note: tr("Hera doesn't read Apple Health here.", "Hera liest Apple Health hier nicht."))
        }
    }

    // MARK: Mac

    private var onTheMac: some View {
        Section {
            SettingsLabel(title: tr("Your iPhone does the reading", "Dein iPhone liest"), symbol: "iphone", tint: ScoreKind.recovery.ink,
                          note: tr("There is no Apple Health for apps on the Mac. Your iPhone sends its finished numbers straight to this Mac.",
                                   "Am Mac gibt es kein Apple Health für Apps. Dein iPhone schickt seine fertigen Zahlen direkt an diesen Mac."))
            NavigationLink { LinkSettingsView() } label: { LinkStateLabel() }
        }
    }

    // MARK: iPhone and iPad

    #if os(iOS)
    @ViewBuilder private func connected(_ sync: HealthSync) -> some View {
        Section {
            state(sync)
            if sync.phase == .notAsked || isMissingAccess {
                Button { ask(sync) } label: { SettingsActionLabel(tr("Choose what Hera may read", "Wähl, was Hera lesen darf"), symbol: "hand.raised") }
            }
            if sync.hasAccessBeenAsked {
                Button { Task { await app.health.refresh() } } label: { SettingsActionLabel(tr("Read now", "Jetzt lesen"), symbol: "arrow.clockwise") }
                    .disabled(isBusy(sync))
            }
        } footer: {
            SettingsFooter(isMissingAccess
                ? tr("This version of Hera can read more than you were asked about.", "Diese Version von Hera kann mehr lesen, als du bisher gefragt wurdest.")
                : HealthReading.deniedLooksEmpty)
        }
        if sync.hasAccessBeenAsked { history(sync) }
        if !sync.problems.isEmpty { problems(sync.problems) }
    }

    private func isBusy(_ sync: HealthSync) -> Bool {
        switch sync.phase {
        case .readingNew, .readingHistory: true
        default: false
        }
    }

    private func ask(_ sync: HealthSync) {
        Task {
            await sync.requestAccess()
            isMissingAccess = await sync.needsNewPermission()
        }
    }

    private func state(_ sync: HealthSync) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.medium) {
                HealthStateLabel()
                if sync.phase == .readingNew { ProgressView().controlSize(.small) }
            }
            if let progress = sync.historyProgress {
                ProgressView(value: progress)
                    .tint(Palette.text)
                    .accessibilityLabel(tr("Reading your past", "Liest deine Vergangenheit"))
                Text(tr("Today is ready already. Keep Hera open and it goes faster.", "Heute ist schon fertig. Lass Hera offen, dann geht es schneller."))
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
            }
        }
    }

    private func history(_ sync: HealthSync) -> some View {
        Section {
            if let day = sync.firstDay {
                SettingsValueRow(title: tr("First day in Apple Health", "Erster Tag in Apple Health"), value: HeraFormat.day(day, withYear: true))
            }
            if let day = sync.oldestRead {
                SettingsValueRow(title: tr("Hera has read back to", "Hera hat gelesen bis"), value: HeraFormat.day(day, withYear: true))
            }
            Button { asksToStartOver = true } label: { SettingsActionLabel(tr("Read everything again", "Alles neu lesen"), symbol: "arrow.counterclockwise") }
                .disabled(isBusy(sync))
        } header: {
            SettingsHeader(tr("Your past", "Deine Vergangenheit"))
        } footer: {
            if let day = sync.sharedSince {
                SettingsFooter(tr("You share values from \(HeraFormat.day(day, withYear: true)) on. Hera doesn't know anything older. \(HealthReading.changeLater)",
                                  "Du teilst Werte ab \(HeraFormat.day(day, withYear: true)). Älteres kennt Hera nicht. \(HealthReading.changeLater)"))
            } else {
                SettingsFooter(tr("Helps after you allowed more, or when older values were added to Apple Health.",
                                  "Hilft, wenn du mehr erlaubt hast oder ältere Werte in Apple Health dazugekommen sind."))
            }
        }
    }

    private func problems(_ texts: [String]) -> some View {
        Section {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                Label(text, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Palette.worse)
            }
        } header: {
            SettingsHeader(tr("Couldn't be read", "Ließ sich nicht lesen"))
        } footer: {
            SettingsFooter(tr("Hera tries again the next time it reads.", "Hera versucht es beim nächsten Lesen wieder."))
        }
    }
    #endif

    // MARK: Calculating

    @ViewBuilder private var calculation: some View {
        if !app.health.isMirror, !app.health.isDemo {
            Section {
                Button { app.health.recalculateEverything() } label: { SettingsActionLabel(tr("Calculate everything again", "Alles neu berechnen"), symbol: "function") }
                    .disabled(app.health.isCalculating)
                if app.health.isCalculating {
                    if let progress = app.health.progress {
                        ProgressView(value: progress).tint(Palette.text).accessibilityLabel(tr("Calculating", "Rechnet"))
                    } else {
                        HStack(spacing: Space.medium) {
                            ProgressView().controlSize(.small)
                            Text(tr("Calculating …", "Rechnet …")).foregroundStyle(Palette.label)
                        }
                    }
                }
            } footer: {
                SettingsFooter(tr("Hera does this by herself after a change. Only needed if a number looks wrong.", "Hera macht das nach jeder Änderung von selbst. Nur nötig, wenn eine Zahl nicht stimmt."))
            }
        }
    }
}

/// What Hera reads, why, and what is missing without it.
private struct WhatIsReadSection: View {
    var body: some View {
        Section {
            ForEach(HealthReading.groups) { group in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: Space.small) {
                        Text(group.items.map(\.text).joined(separator: ", ")).foregroundStyle(Palette.body)
                        Text(group.why.text).foregroundStyle(Palette.label)
                        Text(group.without.text).foregroundStyle(Palette.label)
                    }
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                } label: { SettingsLabel(title: group.title.text, symbol: group.symbol, tint: ScoreKind.recovery.ink) }
                    .disclosureGroupStyle(QuietDisclosureStyle())
            }
        } header: {
            SettingsHeader(HealthReading.title)
        } footer: {
            SettingsFooter(HealthReading.changeLater)
        }
    }
}
