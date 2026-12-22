import SwiftUI
import BinisoftKit
import HeraCore

/// The date as the page's title, the kind of day below it, and the arrows for people who don't swipe.
struct HomeHeader: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            #if os(macOS)
            HStack(spacing: Space.medium) {
                title
                DayArrows()
                Spacer(minLength: 0)
            }
            .padding(.top, Space.large)
            ModePill()
            #else
            title
            HStack(spacing: Space.small) {
                ModePill()
                Spacer(minLength: 0)
                DayArrows()
            }
            #endif
        }
    }

    private var title: some View {
        Button { app.open(.dayPicker) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(HomeDate.title(app.day))
                    .font(.title.bold())
                    .foregroundStyle(Palette.text)
                    .contentTransition(.numericText())
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down")
                    .font(.headline)
                    .foregroundStyle(Palette.label)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: app.day)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(tr("Opens the calendar", "Öffnet den Kalender"))
    }
}

/// ‹ and › change the day, "Today" brings you back.
private struct DayArrows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            if !app.isToday {
                Button { withAnimation(.snappy) { app.day = DayKey(Date()) } } label: {
                    Text(tr("Today", "Heute"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, Space.medium)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            arrow("chevron.left", tr("Previous day", "Vorheriger Tag"), by: -1)
            arrow("chevron.right", tr("Next day", "Nächster Tag"), by: 1).disabled(app.isToday)
        }
        .animation(.snappy, value: app.isToday)
    }

    private func arrow(_ symbol: String, _ title: String, by days: Int) -> some View {
        Button { withAnimation(.snappy) { app.move(byDays: days) } } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(days > 0 && app.isToday ? Palette.track : Palette.body)
                .frame(width: 34, height: 34)
                .background(Palette.raised, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

/// Normal, rest day, sick or travelling. It changes the strain target and marks the day in charts.
private struct ModePill: View {
    @Environment(AppModel.self) private var app

    private var mode: DayMode { app.store.notes[app.day]?.mode ?? .normal }

    var body: some View {
        Menu {
            Section(tr("How is this day?", "Was für ein Tag ist das?")) {
                Picker(tr("Kind of day", "Art des Tages"), selection: choice) {
                    ForEach(DayMode.allCases) { mode in Label(mode.title, systemImage: mode.symbol).tag(mode) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: mode.symbol).imageScale(.small)
                Text(mode.title)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Palette.label)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(mode == .normal ? Palette.body : Palette.info)
            .padding(.horizontal, Space.medium)
            .frame(minHeight: 34)
            .background(mode == .normal ? Palette.raised : Palette.info.opacity(0.14), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(tr("Kind of day: \(mode.title)", "Art des Tages: \(mode.title)"))
        .accessibilityHint(tr("Adjusts today's strain target", "Passt das Ziel für die Belastung an"))
    }

    private var choice: Binding<DayMode> {
        Binding { mode } set: { new in withAnimation(.snappy) { app.store.setMode(new, on: app.day) } }
    }
}

/// What Hera is doing in the background, in one calm line. Gone as soon as everything is there.
struct HomeStatus: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let status {
            HStack(alignment: .center, spacing: Space.medium) {
                Image(systemName: status.symbol).font(.title3).foregroundStyle(Palette.info).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(status.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(status.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                    if let share = status.share {
                        ProgressView(value: min(max(share, 0), 1)).tint(Palette.info).padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Space.medium)
            .background(Palette.info.opacity(0.10), in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        }
    }

    private struct Status {
        let symbol: String
        let title: String
        let text: String
        var share: Double?
    }

    private var status: Status? {
        #if os(iOS)
        if let sync = app.health.sync {
            switch sync.phase {
            case .waitingForUnlock:
                return Status(symbol: "lock.iphone", title: tr("Waiting for your iPhone to be unlocked", "Wartet, bis dein iPhone entsperrt ist"),
                              text: tr("Until then you see the last results.", "Bis dahin siehst du die letzten Ergebnisse."))
            case .readingHistory(let done, let total):
                return Status(symbol: "clock.arrow.circlepath", title: tr("Hera is reading your history", "Hera liest deine bisherigen Daten"),
                              text: tr("Your numbers get more precise while she reads. You can use everything already.",
                                       "Mit jedem Tag werden deine Werte genauer. Du kannst schon alles benutzen."),
                              share: total > 0 ? Double(done) / Double(total) : sync.historyProgress)
            case .unavailable, .notAsked, .idle, .readingNew: break
            }
        }
        #endif
        guard let share = app.health.progress else { return nil }
        return Status(symbol: "sparkles", title: tr("Hera is working out your numbers", "Hera rechnet deine Werte aus"),
                      text: tr("This only happens the first time and after bigger changes.", "Das passiert nur beim ersten Mal und nach größeren Änderungen."), share: share)
    }
}

/// Earlier scores never change without a word. Stays until it was read.
struct HomeChangedScores: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.health.progress == nil, let notice = app.health.changedScores?.notice {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: "sparkles", tint: Palette.info, size: 36)
                        Text(notice.title).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(notice.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Got it", "Verstanden")) { withAnimation(.snappy) { app.health.hasSeenChangedScores() } }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(Palette.accent)
                }
            }
            .transition(.opacity)
        }
    }
}

/// Three quick questions, until they are answered.
struct CheckInCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.isToday, app.store.notes[app.day]?.checkIn.mean == nil {
            Button { app.open(.checkIn) } label: {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "sun.horizon.fill", tint: ScoreKind.energy.ink, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("How do you feel today?", "Wie geht's dir heute?")).font(.headline).foregroundStyle(Palette.text)
                        Text(tr("Three taps: energy, body, mood", "Dreimal tippen: Energie, Körper, Stimmung")).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
                }
                .padding(Space.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            }
            .pressable()
            .transition(.opacity)
        }
    }
}

/// Several signals away from the usual, or signs of fatigue. Calm words and a choice, never a diagnosis.
struct HomeAlerts: View {
    let record: DayRecord

    @Environment(AppModel.self) private var app

    var body: some View {
        // A single quiet hint belongs to the Health Monitor; only clear nights get a card.
        if let alert = record.alert, let level = record.body.level, level != .notice { card(alert, symbol: "heart.text.square.fill") }
        if let alert = record.fatigueAlert { card(alert, symbol: "battery.25percent") }
    }

    private func card(_ alert: HeraAlert, symbol: String) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: symbol, tint: Palette.info, size: 36)
                    Text(alert.title.text).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
                Text(alert.text.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.small) { buttons(alert) }
                    VStack(alignment: .leading, spacing: Space.small) { buttons(alert) }
                }
            }
        }
    }

    @ViewBuilder private func buttons(_ alert: HeraAlert) -> some View {
        let other: DayMode = alert.id == "fatigue" ? .rest : .sick
        if record.mode == .normal {
            Button(other == .rest ? tr("Make it a rest day", "Ruhetag machen") : tr("I feel sick", "Ich bin krank"), systemImage: other.symbol) {
                app.store.setMode(other, on: record.day)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
        }
        Button(tr("See the signals", "Werte ansehen"), systemImage: "waveform.path.ecg") { app.open(.metric(.recovery)) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
    }
}
