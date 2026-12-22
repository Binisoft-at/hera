import SwiftUI
import BinisoftKit
import HeraCore

/// Which body values the page shows. Until somebody chooses, it is the usual ones plus everything with a value that is still shown.
enum BodyChoice {
    static let storageKey = "biology.bodyValues"

    /// Blood pressure stands for both of its numbers.
    static let all: [MetricID] = [.weight, .bodyFat, .waist, .systolic, .gripStrength, .leanMass, .bodyMassIndex, .vo2Max, .restingHeartRate, .hrv,
                                  .bodyTemperature, .oxygen, .respiratoryRate, .glucoseAverage, .glucoseFasting, .heartRateRecovery, .sixMinuteWalk]
    /// Shown even without a value, because people can measure them at home today.
    private static let always: Set<MetricID> = [.weight, .waist, .systolic]
    /// Only on the page when chosen, so it stays short.
    private static let onDemand: Set<MetricID> = [.oxygen, .respiratoryRate, .glucoseAverage, .glucoseFasting, .heartRateRecovery, .sixMinuteWalk]

    static func shown(_ stored: String, hasValue: (MetricID) -> Bool) -> [MetricID] {
        let chosen = Set(stored.split(separator: ",").compactMap { MetricID(rawValue: String($0)) })
        guard chosen.isEmpty else { return all.filter(chosen.contains) }
        return all.filter { always.contains($0) || (!onDemand.contains($0) && hasValue($0)) }
    }

    static func text(_ metrics: [MetricID]) -> String { metrics.map(\.rawValue).joined(separator: ",") }

    static func title(_ metric: MetricID) -> String { metric == .systolic ? BloodPressureSummary.title : metric.title }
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
        BodyChoice.shown(stored) { metric in
            // A tile without a number isn't worth its place. HRV and the like come back tomorrow, so they keep theirs.
            let reach = metric.info.isMeasuredNowAndThen ? MetricGlance.reach(metric) : 365
            return app.health[metric].latest(on: app.day, within: reach) != nil
        }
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
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 640)
        .sheetEdgeColour()
        #endif
    }

    /// The last one stays, because an empty section would look broken.
    private func toggle(_ metric: MetricID) {
        let next = BodyChoice.all.filter { $0 == metric ? !shown.contains($0) : shown.contains($0) }
        guard !next.isEmpty else { return }
        withAnimation(.snappy) { stored = BodyChoice.text(next) }
    }
}
