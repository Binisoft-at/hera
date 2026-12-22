import SwiftUI
import HeraCore

// The text cards of a marker's page: trend, notes, what it is, how to improve it, what influences it.

/// Three bands from left to right with a pin, and the range in words.
struct LabBandBar: View {
    let latest: LabPoint
    let marker: Biomarker
    let unit: LabUnit

    var body: some View {
        let band = LabBand(latest)
        if let inside = band.inside, let position = band.position {
            VStack(spacing: Space.small) {
                GeometryReader { box in bar(inside, position, band.tone, width: box.size.width) }
                    .frame(height: 22)
                    .accessibilityHidden(true)
                if let text = marker.rangeText(low: latest.status?.low, high: latest.status?.high, in: unit) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(latest.status?.source == .report ? tr("Range", "Bereich") : tr("Orientation", "Orientierung")).foregroundStyle(Palette.label)
                        Spacer(minLength: Space.small)
                        Text(text).fontWeight(.semibold).foregroundStyle(Palette.body).monospacedDigit()
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func bar(_ inside: ClosedRange<Double>, _ position: Double, _ tone: LabStatus.Tone, width: CGFloat) -> some View {
        let start = width * CGFloat(inside.lowerBound), end = width * CGFloat(inside.upperBound)
        let isColoured = tone == .good || tone == .outside
        let outer = isColoured ? Palette.worse.opacity(0.3) : Palette.track.opacity(0.6)
        let pin = min(width - 9, max(9, width * CGFloat(position)))
        return ZStack(alignment: .leading) {
            if start > 0 { Capsule().fill(outer).frame(width: start - 2, height: 10) }
            Capsule().fill(isColoured ? Palette.better.opacity(0.75) : Palette.axis.opacity(0.55)).frame(width: max(0, end - start), height: 10).offset(x: start)
            if end < width { Capsule().fill(outer).frame(width: max(0, width - end - 2), height: 10).offset(x: end + 2) }
            Circle()
                .fill(tone.tint)
                .overlay { Circle().strokeBorder(Palette.card, lineWidth: 3) }
                .frame(width: 22, height: 22)
                .offset(x: pin - 11)
                .animation(.snappy, value: position)
        }
        .frame(width: width, height: 22, alignment: .leading)
    }
}

/// Is the change real, or does the value just move by itself?
struct LabTrendCard: View {
    let change: LabChange
    let marker: Biomarker
    let unit: LabUnit

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("Trend", "Verlauf")).font(.headline).foregroundStyle(Palette.text)
                    Spacer(minLength: Space.small)
                    if let symbol = change.symbol { Pill(text: change.word, symbol: symbol, tint: Palette.info) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Self.percent(change.percent)).font(.title.weight(.semibold)).foregroundStyle(Palette.text).contentTransition(.numericText())
                    Text(tr("from \(marker.text(change.old, in: unit))", "von \(marker.text(change.old, in: unit))")).font(.subheadline).foregroundStyle(Palette.label)
                }
                .monospacedDigit()
                if let rise = change.needsRise, let fall = change.needsFall { fluctuation(rise, fall) }
                Text(change.sentence).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func percent(_ value: Double) -> String { HeraFormat.signed(value) + tr("%", "\u{00A0}%") }

    private func fluctuation(_ rise: Double, _ fall: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { box in zone(rise, fall, width: box.size.width) }
                .frame(height: 20)
                .accessibilityHidden(true)
            Text(tr("Normal fluctuation: \(Self.percent(fall)) to \(Self.percent(rise))",
                    "Normale Schwankung: \(Self.percent(fall)) bis \(Self.percent(rise))"))
                .font(.caption)
                .foregroundStyle(Palette.label)
                .monospacedDigit()
        }
    }

    private func zone(_ rise: Double, _ fall: Double, width: CGFloat) -> some View {
        let reach = max(rise, -fall, abs(change.percent)) * 1.15
        func x(_ percent: Double) -> CGFloat { width * CGFloat((percent + reach) / (2 * reach)) }
        let pin = min(width - 8, max(8, x(change.percent)))
        return ZStack(alignment: .leading) {
            Capsule().fill(Palette.track.opacity(0.5)).frame(height: 6)
            Capsule().fill(Palette.info.opacity(0.35)).frame(width: max(0, x(rise) - x(fall)), height: 12).offset(x: x(fall))
            Rectangle().fill(Palette.axis).frame(width: 1.5, height: 18).offset(x: x(0) - 0.75)
            Circle().fill(Palette.info).overlay { Circle().strokeBorder(Palette.card, lineWidth: 2.5) }.frame(width: 18, height: 18).offset(x: pin - 9)
        }
        .frame(width: width, height: 20, alignment: .leading)
    }
}

/// What one needs to know to read this result correctly.
struct LabNotesCard: View {
    let notes: [String]

    var body: some View {
        if !notes.isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.small) {
                    ForEach(notes, id: \.self) { note in
                        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                            Image(systemName: "info.circle").foregroundStyle(Palette.info).accessibilityHidden(true)
                            Text(note).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }
}

/// Before the first value: why it is worth having, and how to add it.
struct BiomarkerEmptyCard: View {
    let marker: Biomarker
    let add: () -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: marker.category.symbol, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("No value yet", "Noch kein Wert")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        Text(marker.category.title).font(.subheadline).foregroundStyle(Palette.label)
                    }
                }
                if marker.isPhenoAgeInput {
                    Label(tr("Counts for your Biological Age", "Zählt für dein biologisches Alter"), systemImage: "hourglass").font(.subheadline).foregroundStyle(Palette.body)
                }
                if marker.kind == .derived {
                    Text(tr("Hera calculates this value as soon as its parts are in one report.", "Hera berechnet diesen Wert, sobald seine Teile in einem Befund stehen."))
                        .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.small) { buttons }
                    VStack(alignment: .leading, spacing: Space.small) { buttons }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button { app.open(.labScan) } label: { Label(tr("Read a report", "Befund einlesen"), systemImage: "doc.text.viewfinder").frame(minHeight: 30) }
        Button(action: add) { Label(tr("Enter a value", "Wert eintragen"), systemImage: "square.and.pencil").frame(minHeight: 30) }
    }
}

struct BiomarkerAboutCard: View {
    let marker: Biomarker

    var body: some View {
        let about = marker.about.text, importance = marker.importance.text
        if !(about + importance).isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(tr("What is \(marker.name)?", "Was ist \(marker.name)?")).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    if !about.isEmpty { Text(about).foregroundStyle(Palette.body) }
                    if !importance.isEmpty {
                        Text(tr("Why it matters", "Warum der Wert zählt")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).padding(.top, 4)
                        Text(importance).foregroundStyle(Palette.body)
                    }
                }
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Space.small)
        }
    }
}

struct BiomarkerTipsCard: View {
    let marker: Biomarker

    var body: some View {
        if !marker.tips.isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    Text(tr("How to improve it", "Was du tun kannst")).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    ForEach(marker.tips) { tip in
                        HStack(alignment: .top, spacing: Space.medium) {
                            SymbolBadge(symbol: tip.symbol, tint: ScoreKind.recovery.ink, size: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tip.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                                Text(tip.text.text).font(.subheadline).foregroundStyle(Palette.body)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Hairline()
                    Text(LabWording.tipsNote).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Only what the marker library and the fixed wording know. Hera doesn't guess here.
struct BiomarkerInfluenceCard: View {
    let marker: Biomarker
    let library: LabLibrary

    private struct Fact: Identifiable {
        var symbol: String
        var text: String
        var id: String { symbol }
    }

    var body: some View {
        let facts = known
        if !facts.isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Text(tr("What influences it", "Was den Wert beeinflusst")).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    ForEach(facts) { fact in
                        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                            Image(systemName: fact.symbol).foregroundStyle(ScoreKind.stress.ink).frame(width: 24).accessibilityHidden(true)
                            Text(fact.text).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                    if marker.variation != nil, let url = LabWording.variationSource {
                        Link(destination: url) {
                            Label(LabWording.variationCredit, systemImage: "arrow.up.right.square")
                                .font(.footnote)
                                .foregroundStyle(Palette.accent)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(.rect)
                        }
                    }
                }
            }
        }
    }

    private var known: [Fact] {
        guard marker.isMeasuredInLab else { return [] }
        var facts: [Fact] = []
        if let variation = marker.variation, variation.cvi > 0 {
            let amount = HeraFormat.number(variation.cvi, decimals: variation.cvi < 3 ? 1 : 0)
            facts.append(Fact(symbol: "waveform.path", text: tr("Your body alone moves it by about \(amount)% from test to test.",
                                                                "Schon von selbst schwankt der Wert um etwa \(amount)\u{00A0}% von Abnahme zu Abnahme.")))
        }
        if marker.fastingRecommended {
            facts.append(Fact(symbol: "fork.knife", text: tr("Food changes it. Go fasting so that your tests can be compared.",
                                                             "Essen verändert den Wert. Geh nüchtern hin, dann kannst du deine Werte vergleichen.")))
        }
        if marker.id == "ck" {
            facts.append(Fact(symbol: "figure.strengthtraining.traditional", text: tr("Hard training alone can raise it for days.", "Hartes Training allein kann den Wert tagelang erhöhen.")))
        }
        if marker.id == "ferritin" {
            facts.append(Fact(symbol: "flame.fill", text: tr("Inflammation raises it. Look at CRP from the same sample.", "Entzündungen erhöhen den Wert. Schau auf CRP aus derselben Probe.")))
        }
        if marker.id == "hba1c" {
            facts.append(Fact(symbol: "drop.fill", text: tr("With a low hemoglobin it is less reliable.", "Bei niedrigem Hämoglobin ist der Wert weniger verlässlich.")))
        }
        let parts = marker.related.compactMap { library[$0]?.name }
        if marker.kind == .derived, !parts.isEmpty {
            facts.append(Fact(symbol: "function", text: tr("It is calculated, so it moves with: \(parts.joined(separator: ", ")).",
                                                           "Der Wert ist berechnet und bewegt sich deshalb mit: \(parts.joined(separator: ", ")).")))
        } else {
            facts.append(Fact(symbol: "building.2.fill", text: tr("Laboratories measure differently. Compare values from the same laboratory.",
                                                                  "Labore messen unterschiedlich. Vergleich am besten Werte aus demselben Labor.")))
        }
        return facts
    }
}
