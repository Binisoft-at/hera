import SwiftUI
import WidgetKit
import HeraCore

/// Home and Lock Screen widgets. They only show the snapshot the app wrote.
@main
struct HeraWidgets: WidgetBundle {
    // The names in the widget gallery are needed before any timeline.
    init() { _ = WidgetBridge.read() }

    var body: some Widget {
        TodayWidget()
        ScoreWidget()
        HealthWidget()
        LockOverviewWidget()
        HealthWidget()
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraToday", provider: OverviewProvider()) { entry in
            TodayWidgetView(entry: entry).containerBackground(Palette.card, for: .widget)
        }
        .configurationDisplayName(tr("Today", "Heute"))
        .description(tr("Strain, recovery and sleep, and what they mean for today.", "Belastung, Erholung und Schlaf, und was sie für heute bedeuten."))
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct ScoreWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HeraScore", intent: FaceIntent.self, provider: FaceProvider()) { entry in
            ScoreWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("One Score", "Ein Score"))
        .description(tr("One score with its most important reason.", "Ein Score mit seinem wichtigsten Grund."))
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct HealthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HealthScore", provider: HealthProvider()) { entry in
            HealthFace(entry: entry).widgetURL(URL(string: "hera://metric/healthScore")).containerBackground(Palette.card, for: .widget)
        }
        .configurationDisplayName(MetricID.healthScore.title)
        .description(tr("Body, Mind and Soul in one ring.", "Körper, Geist und Seele in einem Ring."))
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct LockOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraLock", provider: OverviewProvider()) { entry in
            LockOverviewView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(tr("Hera Today", "Hera heute"))
        .description(tr("Recovery, strain and sleep.", "Erholung, Belastung und Schlaf."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

/// Not one of the scores of the day, so it has a widget of its own.
struct HealthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraHealth", provider: HealthProvider()) { entry in
            HealthWidgetView(entry: entry).widgetURL(URL(string: "hera://metric/healthScore"))
        }
        .configurationDisplayName(MetricID.healthScore.title)
        .description(tr("Body, mind and soul in one number.", "Körper, Geist und Seele in einer Zahl."))
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct HealthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HealthEntry

    var body: some View {
        HealthFace(entry: entry).containerBackground(family == .accessoryCircular ? Color.clear : Palette.card, for: .widget)
    }
}

private struct LockOverviewView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryInline { InlineFace(entry: entry) } else { RectangularFace(entry: entry) }
    }
}

private struct ScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryCircular {
            CircularFace(entry: entry).containerBackground(.clear, for: .widget)
        } else {
            SmallFace(entry: entry).containerBackground(Palette.card, for: .widget)
        }
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View { TodayFace(entry: entry, isLarge: family == .systemLarge) }
}
