import SwiftUI
import HeraCore

/// Everything that moves the number, in groups. A group opens to its values, a value opens its own page.
struct BioContributors: View {
    let result: BioAgeResult
    let labs: LabHistory

    @State private var open: Set<BioGroup> = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What your age is made of", "Woraus sich dein Alter ergibt"),
                         detail: tr("Tap a group to see its values.", "Tippe auf eine Gruppe, dann siehst du ihre Werte."))
            ForEach(result.groups) { group in
                BioGroupCard(group: group, result: result, labs: labs, isOpen: isOpen(group))
            }
        }
        .sensoryFeedback(.selection, trigger: open)
    }

    private func isOpen(_ group: BioGroup) -> Binding<Bool> {
        Binding { open.contains(group) } set: { isOn in
            if isOn { open.insert(group) } else { open.remove(group) }
        }
    }
}

private struct BioGroupCard: View {
    let group: BioGroup
    let result: BioAgeResult
    let labs: LabHistory
    @Binding var isOpen: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// With very large text the years stand below the name instead of next to it.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let rows = result.rows(in: group)
        HeraCard(padding: Space.medium) {
            VStack(alignment: .leading, spacing: 0) {
                header(rows)
                if isOpen {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            Hairline().padding(.vertical, Space.small)
                            BioRowView(row: row, result: result)
                        }
                        if group == .blood, let blood = result.blood { BloodMarkerList(blood: blood, labs: labs) }
                    }
                    .padding(.top, Space.small)
                    .transition(.opacity)
                }
            }
        }
    }

    private func header(_ rows: [BioRow]) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() }
        } label: {
            HStack(spacing: Space.medium) {
                SplitRing(split: result.split(of: group), symbol: group.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title).font(.headline).foregroundStyle(Palette.text)
                    Text(summary(rows)).font(.footnote).foregroundStyle(Palette.label)
                    if typeSize.isAccessibilitySize { YearsText(years: result.years(of: group)) }
                }
                Spacer(minLength: Space.small)
                if !typeSize.isAccessibilitySize { YearsText(years: result.years(of: group)) }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.label)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOpen ? tr("open", "offen") : tr("closed", "geschlossen"))
    }

    private func summary(_ rows: [BioRow]) -> String {
        let known = rows.count { $0.years != nil }
        return known == rows.count ? tr("\(rows.count) values", "\(rows.count) Werte") : tr("\(known) of \(rows.count) values", "\(known) von \(rows.count) Werten")
    }
}

/// How much of a group makes younger (green) and how much older (amber), around the symbol of the group. The part that stays
/// empty stands for the values that are missing; the line next to it says how many.
private struct SplitRing: View {
    let split: BioSplit
    let symbol: String

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: 4)
            let known = 1 - split.missing
            if let share = split.share {
                arc(from: 0, to: share * known, Palette.better)
                arc(from: share * known, to: known, Palette.worse)
            } else {
                // Everything is typical: known, but neither younger nor older.
                arc(from: 0, to: known, Palette.axis)
            }
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func arc(from start: Double, to end: Double, _ color: Color) -> some View {
        // A small gap keeps the two colours apart; a full circle has none.
        let gap = end - start > 0.99 ? 0 : 0.02
        if end - start > 0.03 {
            Circle()
                .trim(from: start + gap, to: end - gap)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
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
        return YearsText.color(nearest.years)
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
