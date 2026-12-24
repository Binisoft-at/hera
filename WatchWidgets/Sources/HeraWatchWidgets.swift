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
        HealthComplication()
        OverviewComplication()
        HealthComplication()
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

struct HealthComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HealthScore", provider: HealthProvider()) { entry in
            HealthFace(entry: entry).widgetURL(URL(string: "hera://health")).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(MetricID.healthScore.title)
        .description(tr("Body, Mind and Soul in one ring.", "Körper, Geist und Seele in einem Ring."))
        .supportedFamilies([.accessoryCircular])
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

struct HealthComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraHealth", provider: HealthProvider()) { entry in
            HealthFace(entry: entry).widgetURL(URL(string: "hera://health")).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(MetricID.healthScore.title)
        .description(tr("Body, mind and soul in one number.", "Körper, Geist und Seele in einer Zahl."))
        .supportedFamilies([.accessoryCircular])
    }
}

private struct ScoreFace: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryCorner {
            let result = entry.result(entry.kind), isAbout = entry.isAbout(entry.kind)
            Text(FaceText.number(result.rounded, isAbout: isAbout))
                .font(.title2.weight(.semibold))
                .foregroundStyle(entry.kind.ink)
                .widgetCurvesContent()
                // The name instead of a bar: on a face in one colour nothing else says which number this is.
                .widgetLabel(entry.kind.title)
                .privacySensitive()
                .widgetURL(FaceLink.url(entry.kind))
                .accessibilityLabel(entry.kind.title)
                .accessibilityValue(FaceText.spoken(result, isAbout: isAbout))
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
