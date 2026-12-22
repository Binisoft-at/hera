import SwiftUI
import HeraCore

extension MetricID {
    /// Values a person measures at home. BMI follows from weight and height.
    var isMeasuredAtHome: Bool { info.group == .body && self != .bodyMassIndex }
}

/// The person's own entries for a body value: add one, or delete a wrong one. The toast offers to undo it.
struct MetricEntriesCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAll = false

    private var entries: [BodyMeasurement] { app.store.measurements.filter { $0.metric == metric } }

    var body: some View {
        if metric.isMeasuredAtHome {
            let entries = entries
            MetricPanel(tr("Your entries", "Deine Einträge")) {
                if entries.isEmpty {
                    MetricNote(tr("All values come from Apple Health so far. You can also enter one yourself.",
                                  "Bisher kommen alle Werte aus Apple Health. Du kannst auch selbst einen eintragen."))
                }
                if !entries.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(entries.prefix(showsAll ? entries.count : 3)) { entry in row(entry) }
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.small) {
                        enter
                        Spacer(minLength: Space.small)
                        more(entries.count)
                    }
                    VStack(alignment: .leading, spacing: Space.small) {
                        enter
                        more(entries.count)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .tint(Palette.accent)
            }
        }
    }

    private var enter: some View {
        Button(tr("Enter a value", "Wert eintragen"), systemImage: "plus") { app.open(.newMeasurement(metric)) }
            .buttonStyle(.hera)
    }

    @ViewBuilder private func more(_ count: Int) -> some View {
        if count > 3 {
            Button { withAnimation(reduceMotion ? nil : .snappy) { showsAll.toggle() } } label: {
                Text(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(count)", "Alle \(count) zeigen")).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
        }
    }

    private func row(_ entry: BodyMeasurement) -> some View {
        HStack(spacing: Space.small) {
            Text(HeraFormat.day(entry.day, withYear: true)).font(.subheadline).foregroundStyle(Palette.body)
            Spacer(minLength: Space.small)
            Text(metric.text(entry.value)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Button { app.store.deleteMeasurement(entry.id) } label: {
                Image(systemName: "trash").font(.footnote).foregroundStyle(Palette.label).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Delete the entry of \(HeraFormat.day(entry.day))", "Eintrag vom \(HeraFormat.day(entry.day)) löschen"))
        }
    }
}
