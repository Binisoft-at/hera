import SwiftUI
import BinisoftKit
import HeraCore

/// Which body values the page shows. Until somebody chooses, it is the usual ones plus everything with a value from the last year.
enum BodyChoice {
    static let storageKey = "biology.bodyValues"

    /// Blood pressure stands for both of its numbers.
    static let all: [MetricID] = [.weight, .bodyFat, .waist, .systolic, .gripStrength, .leanMass, .bodyMassIndex, .vo2Max, .restingHeartRate, .hrv,
                                  .bodyTemperature, .oxygen, .respiratoryRate, .glucoseAverage, .heartRateRecovery, .sixMinuteWalk]
    /// Shown even without a value, because people can measure them at home today.
    private static let always: Set<MetricID> = [.weight, .waist, .systolic]
    /// Only on the page when chosen, so it stays short.
    private static let onDemand: Set<MetricID> = [.oxygen, .respiratoryRate, .glucoseAverage, .heartRateRecovery, .sixMinuteWalk]

    static func shown(_ stored: String, hasValue: (MetricID) -> Bool) -> [MetricID] {
        let chosen = Set(stored.split(separator: ",").compactMap { MetricID(rawValue: String($0)) })
        guard chosen.isEmpty else { return all.filter(chosen.contains) }
        return all.filter { always.contains($0) || (!onDemand.contains($0) && hasValue($0)) }
    }

    static func text(_ metrics: [MetricID]) -> String { metrics.map(\.rawValue).joined(separator: ",") }

    static func title(_ metric: MetricID) -> String { metric == .systolic ? tr("Blood pressure", "Blutdruck") : metric.title }
}

/// Weight, waist, blood pressure and what belongs to them.
struct BodyValues: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(BodyChoice.storageKey) private var stored = ""
    @State private var isChoosing = false

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 156), spacing: Space.medium, alignment: .top)]
    }

    private var shown: [MetricID] {
        BodyChoice.shown(stored) { app.health[$0].latest(on: app.day, within: 365) != nil }
    }

    var body: some View {
        let metrics = shown
        VStack(alignment: .leading, spacing: Space.medium) {
            if app.health.isMirror {
                SectionTitle(tr("Your body", "Dein Körper"))
            } else {
                SectionTitle(tr("Your body", "Dein Körper"), actionTitle: tr("Measure", "Messen")) { app.open(.newMeasurement(nil)) }
            }
            LazyVGrid(columns: columns, spacing: Space.medium) {
                ForEach(metrics) { metric in
                    if metric == .systolic { BloodPressureTile() } else { MetricTile(metric: metric, showsTrend: true) }
                }
            }
            HStack(spacing: Space.medium) {
                link(tr("All metrics", "Alle Messwerte"), "square.grid.2x2") { app.open(.allMetrics) }
                link(tr("Choose", "Auswählen"), "slider.horizontal.3") { isChoosing = true }
            }
        }
        .sheet(isPresented: $isChoosing) { BodyChooser(stored: $stored, shown: metrics) }
    }

    private func link(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, Space.medium)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
    }
}

/// Large boxes to tick, and one button back to the automatic choice.
private struct BodyChooser: View {
    @Binding var stored: String
    let shown: [MetricID]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HeraPage(spacing: Space.small) {
                Text(tr("These values are shown under Biology.", "Diese Werte siehst du unter Biologie."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .padding(.vertical, Space.small)
                ForEach(BodyChoice.all) { metric in
                    ChoiceButton(title: BodyChoice.title(metric), isChosen: shown.contains(metric), isMultiple: true) { toggle(metric) }
                }
                if !stored.isEmpty {
                    Button(tr("Choose automatically", "Automatisch auswählen"), systemImage: "wand.and.stars") { withAnimation(.snappy) { stored = "" } }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .navigationTitle(tr("Your body", "Dein Körper"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 640)
        #endif
    }

    /// The last one stays, because an empty section would look broken.
    private func toggle(_ metric: MetricID) {
        let next = BodyChoice.all.filter { $0 == metric ? !shown.contains($0) : shown.contains($0) }
        guard !next.isEmpty else { return }
        withAnimation(.snappy) { stored = BodyChoice.text(next) }
    }
}

/// Both numbers in one tile, as people say them: "122 to 78".
private struct BloodPressureTile: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let upper = app.health[.systolic].latest(on: app.day, within: 365)
        let lower = upper.flatMap { app.health[.diastolic][$0.day] }
        Button { app.open(upper == nil && !app.health.isMirror ? .newMeasurement(.systolic) : .metric(.systolic)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(tr("Blood pressure", "Blutdruck"), systemImage: MetricID.systolic.symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(MetricID.systolic.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value(upper?.value, lower)).font(.title2.weight(.semibold)).foregroundStyle(upper == nil ? Palette.label : Palette.text).monospacedDigit()
                    if upper != nil { Text(verbatim: "mmHg").font(.caption).foregroundStyle(Palette.label) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text(note(upper?.day)).font(.caption).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.8)
                if let trend = app.health.glance(.systolic, on: app.day).trend { TrendNote(trend: trend, subject: tr("Upper value", "Oberer Wert")) }
            }
            .padding(Space.medium)
            .frame(maxWidth: .infinity, minHeight: MetricTile.heightWithTrend, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(.systolic)
        .accessibilityElement(children: .combine)
    }

    private func value(_ upper: Double?, _ lower: Double?) -> String {
        guard let upper else { return "–" }
        guard let lower else { return HeraFormat.number(upper) }
        return HeraFormat.number(upper) + "/" + HeraFormat.number(lower)
    }

    private func note(_ day: DayKey?) -> String {
        guard let day else { return app.health.isMirror ? tr("No data", "Keine Daten") : tr("Tap to add", "Tippen zum Eintragen") }
        return HeraFormat.relativeDay(day, today: DayKey(Date()))
    }
}
