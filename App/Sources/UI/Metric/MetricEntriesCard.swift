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
                HStack {
                    Button(tr("Enter a value", "Wert eintragen"), systemImage: "plus") { app.open(.newMeasurement(metric)) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    Spacer(minLength: Space.small)
                    if entries.count > 3 {
                        Button(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(entries.count)", "Alle \(entries.count) zeigen")) {
                            withAnimation(.snappy) { showsAll.toggle() }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .tint(Palette.accent)
            }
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
