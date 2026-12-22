import SwiftUI
import WidgetKit
import HeraCore

/// Complications for the watch face and the Smart Stack.
@main
struct HeraWatchWidgets: WidgetBundle {
    // The names in the complication gallery are needed before any timeline.
    init() { _ = WidgetBridge.read() }

    var body: some Widget {
        ScoreComplication()
        OverviewComplication()
    }
}

struct ScoreComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HeraScore", intent: FaceIntent.self, provider: FaceProvider()) { entry in
            ScoreFace(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(tr("Hera Score", "Hera-Score"))
        .description(tr("One of your scores.", "Einer deiner Scores."))
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct OverviewComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraOverview", provider: OverviewProvider()) { entry in
            OverviewFace(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(tr("Hera Today", "Hera heute"))
        .description(tr("Recovery, strain and sleep.", "Erholung, Belastung und Schlaf."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

private struct ScoreFace: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryCorner {
            let result = entry.result(entry.kind)
            Text(result.rounded.map(String.init) ?? "–")
                .font(.title2.weight(.semibold))
                .foregroundStyle(entry.kind.ink)
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: result.value ?? 0, in: 0...100) { Text(entry.kind.title) }
                        .tint(Gradient(colors: entry.kind.gradient))
                }
                .privacySensitive()
                .widgetURL(FaceLink.url(entry.kind))
                .accessibilityLabel(entry.kind.title)
                .accessibilityValue(entry.kind.metric.text(result.value))
        } else {
            CircularFace(entry: entry)
        }
    }
}

private struct OverviewFace: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryInline { InlineFace(entry: entry) } else { RectangularFace(entry: entry) }
    }
}
