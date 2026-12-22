import SwiftUI
import BinisoftKit
import HeraCore

/// Everything Hera read, before anything is stored. Rows that need a look come first.
struct LabReviewPage: View {
    let scan: LabScan

    @Environment(AppModel.self) private var app
    @State private var edited: RowTarget?
    @State private var showsSame = false
    @State private var isAskingReset = false

    struct RowTarget: Identifiable { let id: UUID }

    private var reports: [LabReport] { app.store.labReports }

    var body: some View {
        HeraPage {
            if !scan.unread.isEmpty { unread }
            if scan.drafts.count > 1 { samples }
            if let draft = scan.draft {
                LabDraftHead(draft: draft, hasMorePages: scan.hasMorePages, change: { edit in scan.change(reports, edit) }, readDay: { scan.readDay($0, context: app.labContext) })
                ForEach(banners(draft), id: \.markerId) { banner in
                    LabBannerCard(banner: banner, marker: app.store.labLibrary[banner.markerId], region: app.labRegion)
                }
                ForEach(LabReviewGroup.allCases) { group in section(group, draft) }
                left(draft)
            }
            saveButton
            LabPrivacyLine().padding(.horizontal, 4)
            LabFooter(isMirror: app.health.isMirror)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(tr("Save", "Sichern"), action: save).disabled(!scan.canSave) }
        }
        .task(id: scan.drafts.map(\.id)) { await scan.nameTests(app) }
        .sheet(item: $edited) { target in
            LabRowSheet(scan: scan, rowID: target.id).environment(app).tint(Palette.accent)
        }
    }

    // MARK: Parts

    /// Files that couldn't be read, so nobody believes everything is here.
    private var unread: some View {
        let names = scan.unread.joined(separator: ", ")
        return HeraCard {
            BuddyCard(mood: .supportive, title: tr("I couldn't read everything", "Ich konnte nicht alles lesen"),
                      text: tr("Not read: \(names). Everything else is here. Try the missing one again on its own.",
                               "Nicht gelesen: \(names). Alles andere steht hier. Versuch das Fehlende noch einmal einzeln."))
        }
    }

    private var samples: some View {
        ChipRow(items: Array(scan.drafts.indices), selection: Binding { scan.index } set: { scan.index = $0 }, title: { position in
            guard scan.drafts.indices.contains(position) else { return "" }
            return scan.drafts[position].day.map { HeraFormat.day($0, withYear: true) } ?? tr("Without a day", "Ohne Tag")
        })
        .toScreenEdge()
    }

    /// The same calm banner as on the lab page, so that an important value isn't seen only after saving.
    private func banners(_ draft: LabDraft) -> [RedFlagBanner] {
        let engine = LabStatusEngine(library: app.store.labLibrary, person: app.store.labPerson)
        return draft.banners(engine, today: DayKey(Date())) { day in app.trainedHard(before: day) }
    }

    @ViewBuilder private func section(_ group: LabReviewGroup, _ draft: LabDraft) -> some View {
        let rows = draft.rows.filter { $0.group == group }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                HStack {
                    SectionTitle(group.title, detail: detail(group, rows.count))
                    if group == .same {
                        Button(showsSame ? tr("Hide", "Ausblenden") : tr("Show", "Zeigen")) { withAnimation(.snappy) { showsSame.toggle() } }
                            .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent).frame(minHeight: 44)
                    }
                }
                if group == .asPrinted, scan.isNaming {
                    HStack(spacing: Space.small) {
                        ProgressView().controlSize(.small)
                        Text(tr("I'm looking up which tests these are. You can save already.", "Ich schau gerade nach, welche Tests das sind. Du kannst schon sichern."))
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
                }
                if group != .same || showsSame {
                    HeraCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(rows) { row in
                                if row.id != rows.first?.id { Hairline().padding(.horizontal, Space.large) }
                                LabDraftRowView(row: row, day: draft.day, edit: { edited = RowTarget(id: row.id) }, change: { edit in
                                    withAnimation(.snappy) { scan.changeRow(row.id, reports, edit) }
                                })
                            }
                        }
                    }
                }
            }
            .padding(.top, Space.medium)
        }
    }

    private func detail(_ group: LabReviewGroup, _ count: Int) -> String {
        let number = count == 1 ? tr("1 row", "1 Zeile") : tr("\(count) rows", "\(count) Zeilen")
        switch group {
        case .check: return number + ". " + tr("Compare them with the paper.", "Vergleich sie mit dem Papier.")
        case .conflict: return number + ". " + tr("Which value is right?", "Welcher Wert stimmt?")
        case .asPrinted: return number + ". " + tr("Not in my list. I save them the way they are printed, and you don't have to do anything.",
                                                   "Nicht in meiner Liste. Ich sichere sie so, wie sie gedruckt sind. Du musst nichts tun.")
        case .ready: return number
        case .same: return number + ". " + tr("Nothing to do.", "Nichts zu tun.")
        }
    }

    @ViewBuilder private func left(_ draft: LabDraft) -> some View {
        if draft.leftOutLines > 0 || !scan.skipped.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if draft.leftOutLines > 0 {
                    Text(draft.leftOutLines == 1 ? tr("1 line held no value and was left out.", "1 Zeile enthielt keinen Wert und wurde ausgelassen.")
                        : tr("\(draft.leftOutLines) lines held no value and were left out.", "\(draft.leftOutLines) Zeilen enthielten keinen Wert und wurden ausgelassen."))
                }
                ForEach(Array(scan.skipped.prefix(8).enumerated()), id: \.offset) { _, skipped in Text(skipped.text) }
                if scan.skipped.count > 8 { Text(tr("and \(scan.skipped.count - 8) more", "und \(scan.skipped.count - 8) weitere")) }
            }
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.top, Space.medium)
        }
    }

    private var saveButton: some View {
        VStack(spacing: Space.small) {
            Button(action: save) {
                Text(scan.newCount == 1 ? tr("Save 1 value", "1 Wert sichern") : tr("Save \(scan.newCount) values", "\(scan.newCount) Werte sichern"))
                    .font(.headline)
                    .foregroundStyle(scan.canSave ? Palette.onAccent : Palette.label)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.heraMain).controlSize(.large)
            .disabled(!scan.canSave)
            if let reason { Text(reason).font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center) }
            Button(tr("Start again", "Neu beginnen")) { isAskingReset = true }
                .buttonStyle(.plain).font(.subheadline).foregroundStyle(Palette.accent).frame(minHeight: 44)
                .confirmationDialog(tr("Throw this reading away?", "Das Gelesene verwerfen?"), isPresented: $isAskingReset, titleVisibility: .visible) {
                    Button(tr("Start again", "Neu beginnen"), role: .destructive) { scan.reset() }
                } message: {
                    Text(tr("Nothing of it is stored yet.", "Davon ist noch nichts gespeichert."))
                }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.large)
    }

    /// Why the button is off.
    private var reason: String? {
        if scan.missesDay { return tr("Choose the day of the sample first.", "Wähl zuerst den Tag der Abnahme.") }
        if scan.newCount == 0 { return tr("Nothing new is ticked.", "Es ist nichts Neues angehakt.") }
        return nil
    }

    // MARK: Changes

    private func save() {
        guard let id = scan.save(app) else { return }
        // Closes this sheet and opens the page behind it.
        app.open(.labReport(id))
    }
}
