import SwiftUI
import HeraCore

extension HealthCenter {
    /// Both numbers with the level over several days. The tile, the lab list and the page all ask here.
    func bloodPressure(on day: DayKey) -> BloodPressureSummary? {
        BloodPressureSummary(upper: self[.systolic], lower: self[.diastolic], on: day)
    }
}

extension BloodPressureLevel {
    /// The same tones as everywhere: orange at most, never red.
    var tint: Color {
        switch self {
        case .notElevated: Palette.better
        case .elevated: Palette.info
        case .high: Palette.worse
        }
    }

    /// Goes with the word, so colour is never the only sign.
    var symbol: String {
        switch self {
        case .notElevated: "checkmark"
        case .elevated: "arrow.up.right"
        case .high: "arrow.up"
        }
    }
}

struct PressureLevelLabel: View {
    let level: BloodPressureLevel
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: level.symbol).imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .foregroundStyle(level.tint)
    }
}

/// Three steps, the lowest one below. The one that counts is filled; without a level all stay quiet.
struct PressureLevelMark: View {
    let level: BloodPressureLevel?

    var body: some View {
        VStack(spacing: 2) {
            ForEach(BloodPressureLevel.allCases.reversed(), id: \.self) { step in
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(step == level ? step.tint : Palette.track.opacity(0.45))
            }
        }
        .frame(width: 42, height: 38)
        .accessibilityHidden(true)
    }
}

/// Both numbers in one tile, as people say them: "122 to 78".
struct BloodPressureTile: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let pressure = app.health.bloodPressure(on: app.day)
        Button { app.open(pressure == nil && !app.health.isMirror ? .newMeasurement(.systolic) : .metric(.systolic)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(BloodPressureSummary.title, systemImage: MetricID.systolic.symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(MetricID.systolic.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(pressure?.latestText ?? "–").font(.title2.weight(.semibold)).foregroundStyle(pressure == nil ? Palette.label : Palette.text).monospacedDigit()
                    if pressure != nil { Text(verbatim: "mmHg").font(.caption).foregroundStyle(Palette.label) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text(note(pressure?.latest.day)).font(.caption).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.8)
                if let level = pressure?.level, let text = pressure?.levelText {
                    PressureLevelLabel(level: level, text: text).font(.caption).multilineTextAlignment(.leading)
                } else if let trend = app.health.glance(.systolic, on: app.day).trend {
                    TrendNote(trend: trend, subject: tr("Upper value", "Oberer Wert"))
                }
            }
            .padding(Space.medium)
            .frame(maxWidth: .infinity, minHeight: MetricTile.heightWithTrend, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(.systolic)
        .accessibilityElement(children: .combine)
    }

    private func note(_ day: DayKey?) -> String {
        guard let day else { return app.health.isMirror ? tr("No data", "Keine Daten") : tr("Tap to add", "Tippen zum Eintragen") }
        return HeraFormat.relativeDay(day, today: DayKey(Date()))
    }
}

/// The level on the page of the two numbers: the middle value of several days on the home scale of the guideline, or what is missing for it.
struct BloodPressureCard: View {
    @Environment(AppModel.self) private var app
    @State private var showsWords = false

    var body: some View {
        if let pressure = app.health.bloodPressure(on: app.day) {
            MetricPanel(StatusTopic.bloodPressure.title, info: BloodPressureSummary.about) {
                if pressure.isVeryHigh {
                    Text(BioNote.veryHighBloodPressure.text).font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    Hairline()
                }
                if let level = pressure.level { result(pressure, level) }
                MetricNote(pressure.basis)
                if pressure.level != nil { words }
                MetricSourceRow(source: .bloodPressureGuideline)
            }
        }
    }

    @ViewBuilder private func result(_ pressure: BloodPressureSummary, _ level: BloodPressureLevel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(pressure.medianText).font(.title2.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).monospacedDigit()
                Text(verbatim: "mmHg").font(.caption).foregroundStyle(Palette.label)
                Spacer(minLength: Space.small)
                PressureLevelLabel(level: level, text: level.title).font(.headline)
            }
            Text(level.meaning).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        gauge(.systolic, pressure.upper)
        if let lower = pressure.lower { gauge(.diastolic, lower) }
    }

    @ViewBuilder private func gauge(_ metric: MetricID, _ value: Double) -> some View {
        if let scale = MetricScale.bloodPressure(metric) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(metric.title).font(.caption).foregroundStyle(Palette.label)
                MetricGauge(value: value, scale: scale, tint: metric.tint) { metric.text($0, withUnit: false) }
            }
        }
    }

    private var words: some View {
        DisclosureGroup(isExpanded: $showsWords) {
            VStack(alignment: .leading, spacing: Space.medium) {
                ForEach(StatusTopic.bloodPressure.words) { word in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(word.word.text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text)
                        if let range = word.range { Text(range.text).font(.footnote).foregroundStyle(Palette.body).monospacedDigit() }
                        Text(word.meaning.text).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Space.small)
        } label: {
            Text(tr("What the words mean", "Was die Wörter bedeuten")).font(.footnote.weight(.medium)).foregroundStyle(Palette.accent)
        }
        .tint(Palette.accent)
    }
}
