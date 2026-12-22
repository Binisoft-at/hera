import SwiftUI
import BinisoftKit
import HeraCore

// The small parts every lab page is made of.

extension LabStatus {
    /// Goes with the word, so colour is never the only signal. A value outside is orange, never red.
    var symbol: String {
        switch (source, range) {
        case (.report, .inRange): "checkmark"
        case (.report, .high): "arrow.up"
        case (.report, .low): "arrow.down"
        default: "circle.dashed"
        }
    }

    var tint: Color { tone.tint }
}

extension LabStatus.Tone {
    var tint: Color {
        switch self {
        case .good: Palette.better
        case .outside: Palette.worse
        case .neutral, .none: Palette.label
        }
    }
}

extension LabChange {
    /// An arrow only for a change that is larger than the normal fluctuation. nil when nobody can tell.
    var symbol: String? {
        switch verdict {
        case .rise: "arrow.up.right"
        case .fall: "arrow.down.right"
        case .withinFluctuation: "arrow.right"
        case .noVariationData, .otherLaboratory, .otherConditions: nil
        }
    }

    var word: String {
        switch verdict {
        case .rise: tr("Rising", "Steigend")
        case .fall: tr("Falling", "Fallend")
        case .withinFluctuation: tr("Stable", "Stabil")
        case .noVariationData, .otherLaboratory, .otherConditions: tr("Unclear", "Unklar")
        }
    }
}

/// Three bands with a point: below, inside and above the range. Without a range only a quiet, empty field.
struct LabBandMark: View {
    let band: LabBand

    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = 2
            for part in parts {
                let top = size.height * CGFloat(1 - part.range.upperBound)
                let bottom = size.height * CGFloat(1 - part.range.lowerBound)
                let rect = CGRect(x: 0, y: top + gap / 2, width: size.width, height: max(2, bottom - top - gap))
                context.fill(Path(roundedRect: rect, cornerRadius: 3.5), with: .color(part.isInside ? insideColor : Palette.track.opacity(0.45)))
            }
            guard let position = band.position else { return }
            let wanted = size.height * CGFloat(1 - position)
            let y: CGFloat = min(size.height - 4.5, max(4.5, wanted))
            let ring = CGRect(x: size.width / 2 - 6, y: y - 6, width: 12, height: 12)
            context.fill(Path(ellipseIn: ring), with: .color(Palette.card))
            context.fill(Path(ellipseIn: ring.insetBy(dx: 2, dy: 2)), with: .color(band.tone.tint))
        }
        .frame(width: 42, height: 38)
        .accessibilityHidden(true)
    }

    private struct Part {
        var range: ClosedRange<Double>
        var isInside: Bool
    }

    private var parts: [Part] {
        let third = 1.0 / 3
        guard let inside = band.inside else { return [0...third, third...2 * third, 2 * third...1].map { Part(range: $0, isInside: false) } }
        var parts = [Part(range: inside, isInside: true)]
        if inside.lowerBound > 0 { parts.append(Part(range: 0...inside.lowerBound, isInside: false)) }
        if inside.upperBound < 1 { parts.append(Part(range: inside.upperBound...1, isInside: false)) }
        return parts
    }

    private var insideColor: Color {
        band.tone == .good || band.tone == .outside ? Palette.better.opacity(0.26) : Palette.track
    }
}

/// "In range" with its symbol.
struct LabStatusLabel: View {
    let status: LabStatus?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: status?.symbol ?? "circle.dashed").imageScale(.small).accessibilityHidden(true)
            Text(status?.word ?? LabWording.noRange)
        }
        .foregroundStyle(status?.tint ?? Palette.label)
    }
}

/// One marker of the list. Opens its page.
struct LabRow: View {
    let item: LabListItem
    let isFavourite: Bool
    let unit: LabUnit

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.biomarker(item.id)) } label: { row }
            .buttonStyle(.plain)
            .contextMenu { menu }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue(spoken)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.open(.biomarker(item.id)) }
    }

    private var pressure: BloodPressureSummary? { item.isBloodPressure ? app.health.bloodPressure(on: DayKey(Date())) : nil }
    /// Only while there is no value from a report.
    private var measured: LabHealthValue? { item.latest == nil ? app.health.labValue(item.marker) : nil }

    private var row: some View {
        let measured = measured
        return HStack(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if isFavourite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(ScoreKind.energy.ink) }
                }
                detail(measured)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            graphic(measured)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }

    @ViewBuilder private func detail(_ measured: LabHealthValue?) -> some View {
        if let latest = item.latest {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) { facts(latest) }
                VStack(alignment: .leading, spacing: 2) { facts(latest) }
            }
            .font(.footnote)
            if let old = item.freshness.text { Text(old).font(.caption).foregroundStyle(Palette.label) }
        } else if let pressure {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) { facts(pressure) }
                VStack(alignment: .leading, spacing: 2) { facts(pressure) }
            }
            .font(.footnote)
            if let old = age(pressure) { Text(old).font(.caption).foregroundStyle(Palette.label) }
        } else if let measured {
            HStack(spacing: 6) {
                if measured.isKnown { Text(measured.text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body).monospacedDigit() }
                if measured.isKnown, let trend = measured.glance.trend { TrendNote(trend: trend) }
            }
            if let note = measured.note { Text(note).font(.caption).foregroundStyle(Palette.label) }
        } else {
            Text(tr("No data", "Keine Daten")).font(.footnote).foregroundStyle(Palette.label)
        }
    }

    @ViewBuilder private func facts(_ latest: LabPoint) -> some View {
        Text(latest.result.shownValue(of: item.marker, in: unit)).fontWeight(.semibold).foregroundStyle(Palette.body).monospacedDigit()
        LabStatusLabel(status: latest.status)
    }

    @ViewBuilder private func facts(_ pressure: BloodPressureSummary) -> some View {
        Text(pressure.latestText + "\u{00A0}mmHg").fontWeight(.semibold).foregroundStyle(Palette.body).monospacedDigit()
        if let level = pressure.level, let text = pressure.levelText { PressureLevelLabel(level: level, text: text) }
    }

    private func age(_ pressure: BloodPressureSummary) -> String? { LabFreshness(pressure.latest.day, today: DayKey(Date())).text }

    @ViewBuilder private func graphic(_ measured: LabHealthValue?) -> some View {
        if let pressure {
            PressureLevelMark(level: pressure.level)
        } else if let measured {
            Sparkline(values: measured.glance.line, colors: measured.glance.metric.gradient, size: CGSize(width: 60, height: 26))
        } else {
            HStack(spacing: Space.small) {
                // Only a real change gets an arrow. "Stable" on nearly every row would be noise.
                if let change = item.change, let symbol = change.symbol, change.verdict != .withinFluctuation {
                    Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
                }
                LabBandMark(band: LabBand(item.latest))
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button(isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten"),
               systemImage: isFavourite ? "star.slash" : "star") { app.store.toggleLabFavourite(item.id) }
        Button(tr("Ask Hera about it", "Hera dazu fragen"), systemImage: "bubble.left.and.text.bubble.right") {
            app.open(.buddy(question: item.marker.question))
        }
    }

    private var spoken: String {
        if let pressure { return [pressure.latestText + " mmHg", pressure.levelText, age(pressure)].compactMap { $0 }.joined(separator: ", ") }
        guard let latest = item.latest else { return measured?.spoken ?? tr("No data", "Keine Daten") }
        let change = item.change?.symbol == nil ? nil : item.change?.word
        return [latest.result.shownValue(of: item.marker, in: unit), latest.status?.word ?? LabWording.noRange, change, item.freshness.text]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension Biomarker {
    var question: String { tr("What does my \(name) tell me?", "Was sagt mir mein Wert bei \(name)?") }
}

/// The heading of a topic in the list and in a report. The symbol has a fixed place, so the titles stand in one line.
struct LabSectionHeader: View {
    let title: String
    var symbol: String?
    var count: Int?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 24).accessibilityHidden(true) }
            Text(title).foregroundStyle(Palette.body)
            if let count { Text(verbatim: "\(count)").foregroundStyle(Palette.label).monospacedDigit().accessibilityHidden(true) }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Rows of a card with a line between them.
struct LabRows: View {
    let items: [LabListItem]
    let favourites: Set<String>

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Hairline() }
                LabRow(item: item, isFavourite: favourites.contains(item.id), unit: app.store.labUnit(item.marker))
            }
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, 4)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
    }
}

/// A value a doctor should see. Calm colours, the fixed wording of HeraLabs, and buttons to call on the iPhone.
struct LabBannerCard: View {
    let banner: RedFlagBanner
    let marker: Biomarker?
    let region: LabRegion
    /// Opens the value. nil on its own page.
    var open: (() -> Void)?

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .top, spacing: Space.medium) {
                    SymbolBadge(symbol: "stethoscope", tint: Palette.worse)
                    VStack(alignment: .leading, spacing: 4) {
                        if let marker { Text(marker.name).font(.headline).foregroundStyle(Palette.text) }
                        Text(banner.text(region)).font(.subheadline).foregroundStyle(Palette.body)
                        ForEach(banner.noteTexts, id: \.self) { note in Text(note).font(.footnote).foregroundStyle(Palette.label) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !numbers.isEmpty || open != nil { buttons }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var buttons: some View {
        HStack(spacing: Space.small) {
            if let open {
                Button(action: open) { Text(tr("Show the value", "Wert ansehen")).frame(minHeight: 30) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            ForEach(numbers, id: \.self) { number in
                if let url = URL(string: "tel:" + number) {
                    Link(destination: url) { Label(tr("Call \(number)", "\(number) anrufen"), systemImage: "phone.fill").frame(minHeight: 30) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(Palette.accent)
                }
            }
        }
    }

    /// The emergency number only for values laboratories report by phone; else the Austrian health line.
    private var numbers: [String] {
        guard !PlatformInfo.isMac, banner.timing == .now else { return [] }
        return banner.level == .urgent ? region.emergencyNumbers : [region.healthLine].compactMap { $0 }
    }
}

/// The sentence at the end of every lab page.
struct LabFooter: View {
    var isMirror = false
    /// Off in sheets, where a page can't open, and on a value's page, which has the link next to its ranges.
    var showsGuide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsGuide { BloodTestGuideLink() }
            if isMirror {
                Text(tr("Lab values come from your iPhone. A report you read on this Mac stays on this Mac.",
                        "Laborwerte kommen von deinem iPhone. Ein Befund, den du hier einliest, bleibt auf diesem Mac."))
            }
            Text(LabWording.footer)
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .padding(.top, Space.small)
    }
}
