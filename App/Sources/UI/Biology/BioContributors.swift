import SwiftUI
import HeraCore

/// Everything that moves the number, area by area around the own age. An area opens to its values, a value opens its own page.
struct BioContributors: View {
    let result: BioAgeResult
    let labs: LabHistory

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open: Set<BioGroup> = []

    /// The chevron at the end of every row, which the header leaves free.
    private static let chevron: CGFloat = 14

    var body: some View {
        let widest = max(1, result.groups.compactMap { result.years(of: $0) }.map { abs($0) }.max() ?? 1)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What your age is made of", "Woraus sich dein Alter ergibt"))
            HeraCard {
                VStack(alignment: .leading, spacing: 0) {
                    BalanceHeader().padding(.trailing, Self.chevron + 4)
                    ForEach(result.groups) { group in
                        let rows = result.rows(in: group)
                        header(group, rows, widest: widest)
                        if open.contains(group) { values(group, rows).transition(.opacity) }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: open)
    }

    private func header(_ group: BioGroup, _ rows: [BioRow], widest: Double) -> some View {
        let isOpen = open.contains(group), known = rows.count { $0.years != nil }
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { if isOpen { open.remove(group) } else { open.insert(group) } }
        } label: {
            HStack(spacing: 4) {
                BalanceRow(title: group.title, years: result.years(of: group), widest: widest, symbol: group.symbol,
                           known: known < rows.count ? (have: known, all: rows.count) : nil)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Palette.label)
                    .rotationEffect(.degrees(isOpen ? 180 : 0)).frame(width: Self.chevron)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isOpen ? tr("Closes the values", "Schließt die Werte") : tr("Shows the values", "Zeigt die Werte"))
    }

    private func values(_ group: BioGroup, _ rows: [BioRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                Hairline().padding(.vertical, Space.small)
                BioRowView(row: row, result: result)
            }
            if group == .blood, let blood = result.blood { BloodMarkerList(blood: blood, labs: labs) }
            // The next area doesn't need a line above it when there is none.
            if group != result.groups.last { Hairline().padding(.vertical, Space.small) }
        }
    }
}

/// One value: what it is, where it lies on its scale, and the years it adds or takes away.
struct BioRowView: View {
    let row: BioRow
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var curve: [BioCurvePoint] = []

    var body: some View {
        Button { app.open(row.place(in: result)) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Spacer(minLength: Space.small)
                    if !typeSize.isAccessibilitySize { YearsText(years: row.years, font: .subheadline) }
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Palette.label)
                }
                if typeSize.isAccessibilitySize { YearsText(years: row.years, font: .subheadline) }
                if let gauge = row.gauge, row.value != nil { scale(gauge) }
                Text(detail).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .task(id: app.health.key(result)) { curve = BioAgeEngine.detail(of: row, in: result).curve }
    }

    private func scale(_ gauge: ClosedRange<Double>) -> some View {
        HStack(spacing: Space.small) {
            Text(row.gaugeText(gauge.lowerBound, gramsPerDrink: gramsPerDrink))
            TickGaugeView(value: row.value, range: gauge, color: tickColor)
            Text(row.gaugeText(gauge.upperBound, gramsPerDrink: gramsPerDrink))
        }
        .font(.caption2)
        .foregroundStyle(Palette.axis)
        .monospacedDigit()
        .accessibilityHidden(true)
    }

    /// A tick is green where the value would make younger, and amber where it would make older.
    private func tickColor(_ value: Double) -> Color {
        guard let nearest = curve.min(by: { abs($0.x - value) < abs($1.x - value) }) else { return Palette.axis }
        return YearsText.fill(nearest.years)
    }

    private var detail: String {
        guard row.value != nil else {
            let gap = result.gaps.first { $0.item == row.item.id }
            return gap?.text ?? tr("No value yet", "Noch kein Wert")
        }
        let value = row.text(gramsPerDrink: gramsPerDrink)
        return [value, row.years == nil ? row.item.status.title : row.typicalNote].compactMap { $0 }.joined(separator: " · ")
    }

    private var gramsPerDrink: Double { app.store.person.gramsPerDrink }
}

/// The nine values behind the blood test, each with its own share.
private struct BloodMarkerList: View {
    let blood: BioBloodSummary
    let labs: LabHistory

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline().padding(.vertical, Space.small)
            Text(tr("The nine values of your blood test", "Die neun Werte deines Bluttests"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.body)
                .padding(.vertical, 4)
            ForEach(blood.markers) { marker in line(marker) }
            NoteLine(symbol: "info.circle", text: BioTexts.labVariation).padding(.top, Space.small)
        }
    }

    private func line(_ marker: BioBloodSummary.Marker) -> some View {
        let point = marker.isFilled ? nil : point(marker.marker), years = marker.isFilled ? nil : marker.years
        return Button { app.open(.contributor(page(marker.marker), among: blood.markers.map { page($0.marker) })) } label: {
            HStack(spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(page(marker.marker).title).font(.subheadline).foregroundStyle(Palette.text)
                    if let point {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 5) { facts(point) }
                            VStack(alignment: .leading, spacing: 2) { facts(point) }
                        }
                        .font(.footnote)
                    } else {
                        Text(standIn(marker.marker)).font(.footnote).foregroundStyle(Palette.label)
                    }
                    if typeSize.isAccessibilitySize { YearsText(years: years, font: .subheadline) }
                }
                Spacer(minLength: Space.small)
                if !typeSize.isAccessibilitySize { YearsText(years: years, font: .subheadline) }
                if let point { LabBandMark(band: LabBand(point)) }
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// A value that is on the report but can't count, like creatinine with creatine, isn't missing.
    private func standIn(_ marker: PhenoMarker) -> String {
        self.point(marker) == nil ? tr("Missing, a typical value stands in", "Fehlt, ein typischer Wert springt ein")
            : tr("Doesn’t count, a typical value stands in", "Zählt nicht mit, ein typischer Wert springt ein")
    }

    private func point(_ marker: PhenoMarker) -> LabPoint? { labs.latest(marker.labMarker) ?? labs.latest(marker.rawValue) }

    /// All nine pages, also those of missing values: they say what the value is and how to get it.
    private func page(_ marker: PhenoMarker) -> BioPage {
        let id = point(marker)?.result.markerId ?? marker.labMarker
        let known = labs.engine.library[id]
        return BioPage(kind: .marker(known?.cardId ?? id), title: known?.name ?? marker.title)
    }

    /// The value and its range word, like in the list of lab values.
    @ViewBuilder private func facts(_ point: LabPoint) -> some View {
        let own = labs.engine.library[point.result.markerId ?? ""]
        let marker = own.flatMap { labs.engine.library[$0.cardId] } ?? own
        // In the unit chosen on the page of the value.
        Text(point.result.shownValue(of: marker, in: marker.map { app.store.labUnit($0) })).fontWeight(.semibold).foregroundStyle(Palette.body).monospacedDigit()
        LabStatusLabel(status: point.status)
    }
}
