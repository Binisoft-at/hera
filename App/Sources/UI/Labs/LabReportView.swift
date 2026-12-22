import SwiftUI
import BinisoftKit
import HeraCore

/// One report with all its values by topic. Everything can be corrected, and deleting can be undone.
struct LabReportView: View {
    let id: UUID

    @Environment(AppModel.self) private var app

    var body: some View {
        let history = app.store.labHistory
        Group {
            if let report = history.reports.first(where: { $0.id == id }) {
                LabReportPage(report: report, history: history)
            } else {
                HeraPage {
                    HeraCard {
                        EmptyHint(symbol: "doc.text", title: tr("This report is gone", "Diesen Befund gibt es nicht mehr"),
                                  message: tr("It was deleted. The list shows what is left.", "Er wurde gelöscht. Die Liste zeigt, was noch da ist."),
                                  actionTitle: tr("Show all lab values", "Alle Laborwerte zeigen"), action: { app.open(.biomarkers) }, hera: .uncertain)
                    }
                }
            }
        }
        .respectsReduceMotion()
        .navigationTitle(tr("Report", "Befund"))
        .inlineNavigationTitle()
    }
}

private struct LabReportPage: View {
    let report: LabReport
    let history: LabHistory

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isEditingHead = false
    @State private var isAdding = false
    @State private var edited: LabEditTarget?

    private struct Topic: Identifiable {
        var id: String
        var title: String
        var symbol: String
        var points: [LabPoint]
    }

    private var points: [LabPoint] { history.points(in: report.id) }

    private var topics: [Topic] {
        let library = history.engine.library
        func category(_ point: LabPoint) -> LabCategory? { point.result.markerId.flatMap { library[$0]?.category } }
        let printed = points.filter { app.store.editTarget($0) != nil }, calculated = points.filter { app.store.editTarget($0) == nil }
        var topics = LabCategory.allCases.compactMap { topic -> Topic? in
            let own = printed.filter { category($0) == topic }
            return own.isEmpty ? nil : Topic(id: topic.rawValue, title: topic.title, symbol: topic.symbol, points: own)
        }
        let unknown = printed.filter { category($0) == nil }
        if !unknown.isEmpty { topics.append(Topic(id: "unknown", title: tr("Other tests", "Andere Tests"), symbol: "questionmark", points: unknown)) }
        if !calculated.isEmpty { topics.append(Topic(id: "computed", title: LabWording.computed, symbol: "function", points: calculated)) }
        return topics
    }

    /// Only for values that are still the newest of their marker.
    private var banners: [RedFlagBanner] {
        history.banners(today: DayKey(Date())) { day in app.trainedHard(before: day) }.filter { banner in
            banner.day == report.day && history.points(in: report.id).contains { $0.result.markerId == banner.markerId && $0.status?.flag?.level == banner.level }
        }
    }

    var body: some View {
        HeraPage {
            head
            ForEach(banners, id: \.markerId) { banner in
                LabBannerCard(banner: banner, marker: history.engine.library[banner.markerId], region: app.labRegion) { app.open(.biomarker(banner.markerId)) }
            }
            ForEach(topics) { topic in section(topic) }
            origin
            LabFooter(isMirror: app.health.isMirror, showsGuide: true)
        }
        .toolbar { toolbar }
        .sheet(isPresented: $isEditingHead) { LabHeadSheet(report: report).environment(app).tint(Palette.accent) }
        .sheet(isPresented: $isAdding) { LabEntrySheet(markerID: nil, report: report).environment(app).tint(Palette.accent) }
        .sheet(item: $edited) { target in LabEditSheet(target: target).environment(app).tint(Palette.accent) }
    }

    // MARK: Head

    private var head: some View {
        let count = history.count(in: report.id)
        return HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(HeraFormat.day(report.day, withYear: true)).font(.title.weight(.semibold)).foregroundStyle(Palette.text).minimumScaleFactor(0.7)
                    Text(details).font(.subheadline).foregroundStyle(Palette.label)
                }
                if count.compared > 0 {
                    LabTicks(count: count)
                    Text(count.text).font(.headline).foregroundStyle(Palette.body).monospacedDigit()
                } else {
                    Text(tr("This report has no ranges. Edit a value to add one.", "Dieser Befund nennt keine Bereiche. Bearbeite einen Wert, um einen einzutragen."))
                        .font(.subheadline).foregroundStyle(Palette.body)
                }
                Button { isEditingHead = true } label: {
                    Label(tr("Edit day and laboratory", "Tag und Labor bearbeiten"), systemImage: "pencil").font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var details: String {
        let fasting = report.fasting.map { $0 ? tr("fasting", "nüchtern") : tr("not fasting", "nicht nüchtern") }
        let time = report.time.map { tr("at \($0.text)", "um \($0.text)") }
        return [report.lab ?? tr("Laboratory not given", "Labor nicht angegeben"), time, fasting].compactMap { $0 }.joined(separator: " · ")
    }

    private var origin: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: "lock.fill").accessibilityHidden(true)
            Text(tr("Hera keeps only these values. The photo or file itself was not stored.", "Hera behält nur diese Werte. Das Foto oder die Datei wurde nicht gespeichert."))
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .padding(.top, Space.medium)
    }

    // MARK: Values

    private func section(_ topic: Topic) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            LabSectionHeader(title: topic.title, symbol: topic.symbol)
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(topic.points) { point in
                        if point.id != topic.points.first?.id { Hairline().padding(.horizontal, Space.large) }
                        row(point)
                    }
                }
            }
        }
        .padding(.top, Space.small)
    }

    private func row(_ point: LabPoint) -> some View {
        let marker = point.result.markerId.flatMap { history.engine.library[$0] }, target = app.store.editTarget(point)
        return HStack(spacing: 0) {
            Button {
                if let marker { app.open(.biomarker(marker.id)) } else { edited = target }
            } label: { label(point, marker) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            if let target {
                Menu { menu(target) } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel(tr("More for \(marker?.name ?? point.result.printedName)", "Mehr für \(marker?.name ?? point.result.printedName)"))
            }
        }
        .padding(.leading, Space.large)
        .padding(.trailing, target == nil ? Space.large : 4)
        .contextMenu { if let target { menu(target) } }
    }

    private func label(_ point: LabPoint, _ marker: Biomarker?) -> some View {
        HStack(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 3) {
                Text(marker?.name ?? point.result.printedName).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { facts(point, marker) }
                    VStack(alignment: .leading, spacing: 2) { facts(point, marker) }
                }
                .font(.footnote)
                if marker == nil { Text(tr("Tap to choose a marker", "Tippen, um einen Marker zu wählen")).font(.caption).foregroundStyle(Palette.accent) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            LabBandMark(band: LabBand(point))
        }
        .padding(.vertical, Space.small)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }

    @ViewBuilder private func facts(_ point: LabPoint, _ marker: Biomarker?) -> some View {
        Text(point.result.shownValue(of: marker, in: marker.map { app.store.labUnit($0) })).fontWeight(.semibold).foregroundStyle(Palette.body).monospacedDigit()
        LabStatusLabel(status: point.status)
    }

    @ViewBuilder private func menu(_ target: LabEditTarget) -> some View {
        Button(tr("Edit", "Bearbeiten"), systemImage: "pencil") { edited = target }
        Button(tr("Delete this value", "Diesen Wert löschen"), systemImage: "trash", role: .destructive) { app.store.removeResult(target.resultID, from: target.reportID) }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(tr("Add a value", "Wert hinzufügen"), systemImage: "plus") { isAdding = true }
                Button(tr("Edit day and laboratory", "Tag und Labor bearbeiten"), systemImage: "pencil") { isEditingHead = true }
                ShareLink(item: LabExport(reports: [report], library: history.engine.library), preview: SharePreview(HeraFormat.day(report.day, withYear: true))) {
                    Label(tr("Export as CSV", "Als CSV exportieren"), systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(tr("Delete the report", "Befund löschen"), systemImage: "trash", role: .destructive) {
                    dismiss()
                    app.store.deleteReport(report.id)
                }
            } label: {
                Label(tr("More", "Mehr"), systemImage: "ellipsis")
            }
            .toolbarMenu()
        }
    }
}

/// Day, laboratory and fasting of a stored report.
struct LabHeadSheet: View {
    let report: LabReport

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var lab = ""
    @State private var fasting: Bool?

    var body: some View {
        NavigationStack {
            Form {
                LabSampleFields(day: $day, lab: $lab, fasting: $fasting).labRows()
                Section {
                } footer: {
                    Text(tr("Write the laboratory the same way each time. Hera compares values only within one laboratory.",
                            "Schreib das Labor immer gleich. Hera vergleicht Werte nur innerhalb eines Labors."))
                }
            }
            .formStyle(.grouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(tr("Edit report", "Befund bearbeiten"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Save", "Sichern"), action: save) }
            }
        }
        .sheetFrame(minWidth: 460, minHeight: 360)
        .sheetEdgeColour()
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
        .onAppear {
            day = report.day.start()
            lab = report.lab ?? ""
            fasting = report.fasting
        }
    }

    private func save() {
        var new = report
        let name = lab.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.day != DayKey(day) { new.time = nil }
        new.day = DayKey(day)
        new.lab = name.isEmpty ? nil : name
        new.fasting = fasting
        if new != report { app.store.saveReports([new], message: tr("Report changed", "Befund geändert")) }
        dismiss()
    }
}
