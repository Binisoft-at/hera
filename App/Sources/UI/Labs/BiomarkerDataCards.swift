import SwiftUI
import HeraCore

// The cards of a marker's page with ranges, connected values and all tests.

/// Where the bands come from: the report first, then the orientation in grey, then the best zone of a guideline.
struct BiomarkerRangeCard: View {
    let marker: Biomarker
    let latest: LabPoint?
    let engine: LabStatusEngine
    let unit: LabUnit

    private var day: DayKey { latest?.day ?? DayKey(Date()) }

    private var general: String? {
        engine.generalRange(of: marker, on: day).flatMap { marker.rangeText(low: $0.low, high: $0.high, in: unit) }
    }

    private var best: String? {
        engine.optimalBounds(of: marker, on: day).flatMap { marker.rangeText(low: $0.low, high: $0.high, in: unit) }
    }

    private var printed: String? {
        guard let status = latest?.status, status.source == .report else { return nil }
        return marker.rangeText(low: status.low, high: status.high, in: unit)
    }

    var body: some View {
        if latest != nil || general != nil || best != nil {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Text(tr("Ranges", "Bereiche")).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    if latest != nil {
                        part(tr("From your report", "Aus deinem Befund"), printed ?? LabWording.noRange, color: printed == nil ? Palette.track : Palette.better,
                             note: printed == nil ? tr("Edit the value to add the range of your lab.", "Bearbeite den Wert, um den Bereich deines Labors einzutragen.") : nil)
                    }
                    if let general {
                        Hairline()
                        part(tr("Orientation: typical, not verified", "Orientierung: typisch, nicht geprüft"), general, color: Palette.axis, note: marker.evidence.text, link: marker.sourceURL)
                    }
                    if let best {
                        Hairline()
                        part(tr("Best zone", "Beste Zone"), best, color: Palette.info, note: marker.optimal?.note.text, link: marker.optimal?.sourceURL)
                    }
                }
            }
        }
    }

    private func part(_ title: String, _ value: String, color: Color, note: String?, link: URL? = nil) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            Capsule().fill(color).frame(width: 4).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.footnote).foregroundStyle(Palette.label)
                Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                if let note { Text(note).font(.footnote).foregroundStyle(Palette.body) }
                if let link {
                    Link(destination: link) { Label(tr("Source", "Quelle"), systemImage: "arrow.up.right.square").font(.footnote.weight(.medium)).frame(minHeight: 32).contentShape(.rect) }
                        .tint(Palette.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Values to read together with this one, and values Hera calculates from it.
struct BiomarkerRelatedCard: View {
    let marker: Biomarker
    let history: LabHistory

    @Environment(AppModel.self) private var app

    private var related: [Biomarker] {
        var seen: Set<String> = [marker.id]
        return marker.related.compactMap { history.engine.library[$0] }.compactMap { history.engine.library[$0.cardId] }.filter { seen.insert($0.id).inserted }
    }

    /// Derived values that have a number and use this marker.
    private var derived: [Biomarker] {
        let known = Set(related.map(\.id))
        return history.markers.filter { $0.kind == .derived && $0.id != marker.id && $0.related.contains(marker.id) && !known.contains($0.id) }
    }

    var body: some View {
        if !related.isEmpty { card(marker.kind == .derived ? tr("Calculated from", "Berechnet aus") : tr("Read together with", "Zusammen ansehen mit"), related) }
        if !derived.isEmpty { card(tr("Calculated with it", "Damit berechnet"), derived) }
    }

    private func card(_ title: String, _ markers: [Biomarker]) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Palette.text).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                ForEach(markers) { item in
                    if item.id != markers.first?.id { Hairline() }
                    row(item)
                }
            }
        }
    }

    private func row(_ item: Biomarker) -> some View {
        let latest = history.latest(item.id)
        return Button { app.open(.biomarker(item.id)) } label: {
            HStack(spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let latest { LabStatusLabel(status: latest.status).font(.footnote) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Text(value(item, latest)).font(.subheadline.weight(.semibold)).foregroundStyle(latest == nil ? Palette.label : Palette.text).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func value(_ item: Biomarker, _ latest: LabPoint?) -> String {
        if let latest { return latest.result.shownValue(of: item, in: app.store.labUnit(item)) }
        guard let metric = item.healthMetric else { return tr("No data", "Keine Daten") }
        let glance = app.health.glance(metric, on: DayKey(Date()))
        return glance.value == nil ? tr("No data", "Keine Daten") : glance.valueText
    }
}

/// Every test, newest first. A row opens its report; the menu corrects or deletes the value.
struct BiomarkerTestsCard: View {
    let marker: Biomarker
    let points: [LabPoint]
    let unit: LabUnit
    let add: () -> Void
    let edit: (LabEditTarget) -> Void

    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    private var newestFirst: [LabPoint] { points.reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("All measurements", "Alle Messungen"), actionTitle: tr("Add", "Eintragen"), action: add)
            if points.isEmpty {
                Text(tr("Nothing measured yet.", "Noch nichts gemessen.")).font(.subheadline).foregroundStyle(Palette.label).padding(.horizontal, 4)
            } else {
                HeraCard(padding: 0) { rows }
            }
        }
        .padding(.top, Space.large)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(showsAll ? newestFirst : Array(newestFirst.prefix(6))) { point in
                if point.id != newestFirst.first?.id { Hairline().padding(.horizontal, Space.large) }
                row(point)
            }
            if points.count > 6 {
                Hairline().padding(.horizontal, Space.large)
                Button { withAnimation(.snappy) { showsAll.toggle() } } label: {
                    Text(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(points.count)", "Alle \(points.count) zeigen"))
                        .font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent).frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ point: LabPoint) -> some View {
        HStack(spacing: 0) {
            Button { app.open(.labReport(point.reportId)) } label: { label(point) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(tr("Opens the report", "Öffnet den Befund"))
            Menu { menu(point) } label: {
                Image(systemName: "ellipsis").foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(tr("More for \(HeraFormat.day(point.day, withYear: true))", "Mehr für \(HeraFormat.day(point.day, withYear: true))"))
        }
        .padding(.leading, Space.large)
        .padding(.trailing, 4)
        .contextMenu { menu(point) }
    }

    private func label(_ point: LabPoint) -> some View {
        HStack(spacing: Space.small) {
            VStack(alignment: .leading, spacing: 2) {
                Text(HeraFormat.day(point.day, withYear: true)).font(.subheadline).foregroundStyle(Palette.text)
                Text(detail(point)).font(.caption).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            Text(point.result.shownValue(of: marker, in: unit)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Image(systemName: point.status?.symbol ?? "circle.dashed").font(.footnote.weight(.semibold)).foregroundStyle(point.status?.tint ?? Palette.label)
                .frame(width: 20)
                .accessibilityLabel(point.status?.word ?? LabWording.noRange)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 54)
        .contentShape(.rect)
    }

    private func detail(_ point: LabPoint) -> String {
        let fasting = point.fasting == true ? tr("fasting", "nüchtern") : nil
        let origin = point.result.origin.isComputed ? LabWording.computed : nil
        let text = [point.lab, point.time?.text, fasting, origin].compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? tr("Report", "Befund") : text
    }

    @ViewBuilder private func menu(_ point: LabPoint) -> some View {
        Button(tr("Open the report", "Befund öffnen"), systemImage: "doc.text") { app.open(.labReport(point.reportId)) }
        if let target = app.store.editTarget(point) {
            Button(tr("Edit", "Bearbeiten"), systemImage: "pencil") { edit(target) }
            Button(tr("Delete this value", "Diesen Wert löschen"), systemImage: "trash", role: .destructive) { app.store.removeResult(target.resultID, from: target.reportID) }
        }
    }
}
