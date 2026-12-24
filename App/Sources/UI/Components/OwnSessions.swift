import SwiftUI
import HeraCore

/// Imported and own sessions, so they are found again outside of the "+" page: play, look at the last time, delete.
struct OwnSessionsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let stored = app.store.sessions
        if !stored.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Your sessions", "Deine Einheiten"), detail: tr("Start them whenever you like, without a program.", "Starte sie, wann du magst, auch ohne Programm."))
                HeraCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(stored) { session in
                            if session.id != stored.first?.id { Hairline().padding(.leading, 60) }
                            row(session)
                        }
                    }
                }
            }
        }
    }

    private func row(_ session: StoredPlan<ProgramItem>) -> some View {
        let item = session.content
        return Button { app.open(.session(.item(item))) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: item.symbol, tint: item.isCalm ? ScoreKind.stress.ink : ScoreKind.strain.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body).foregroundStyle(Palette.text)
                    lastTime(item).font(.footnote).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button(tr("Start", "Starten"), systemImage: "play.fill") { app.open(.session(.item(item))) }
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { app.store.deletePlan(session.id) }
        }
    }

    private func lastTime(_ item: ProgramItem) -> Text {
        guard let day = app.store.ownSessions.filter({ $0.item == item.key }).map(\.day).max() else { return Text(tr("Not done yet", "Noch nicht gemacht")) }
        let text = HeraFormat.day(day)
        return Text("\(StatSign.last.inline) \(text)").accessibilityLabel(tr("Last time: \(text)", "Zuletzt: \(text)"))
    }
}

/// Sessions that were done on a day without being part of a plan.
struct OwnSessionsDone: View {
    let day: DayKey

    @Environment(AppModel.self) private var app

    var body: some View {
        let marks = app.store.ownSessions.filter { $0.day == day }
        if !marks.isEmpty {
            HeraCard(padding: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Also done", "Auch gemacht")).font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
                        .padding(.horizontal, Space.large)
                        .padding(.top, Space.medium)
                    // As in the plan: the tick has a margin of its own.
                    ForEach(marks) { mark in row(mark).padding(.leading, 4).padding(.trailing, Space.large) }
                }
                .padding(.bottom, 4)
            }
        }
    }

    private func row(_ mark: DoneMark) -> some View {
        let item = app.store.sessionItem(mark.item)
        return HStack(spacing: Space.medium) {
            Image(systemName: mark.state == .partly ? "circle.lefthalf.filled" : "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(Palette.better)
                .frame(width: 44, height: 44)
                .accessibilityLabel(mark.state == .partly ? tr("Partly done", "Teilweise erledigt") : tr("Done", "Erledigt"))
            VStack(alignment: .leading, spacing: 2) {
                Text(item?.title ?? tr("Own session", "Eigene Einheit")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                if let text = detail(mark) { Text(text).font(.footnote).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.small)
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button(tr("Delete entry", "Eintrag löschen"), systemImage: "trash", role: .destructive) { app.store.deleteOwnSession(mark) }
        }
    }

    private func detail(_ mark: DoneMark) -> String? {
        var parts: [String] = []
        if let at = mark.at { parts.append(ClockTime(at).text) }
        if let seconds = mark.seconds, seconds >= 30 { parts.append(HeraFormat.duration(minutes: max(1, (seconds / 60).rounded()))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
