import SwiftUI
import WidgetKit
import HeraCore

/// The Health Score for a widget or a complication. It moves over weeks, so the first entry stays until the app writes a new one. The
/// others, one after each midnight, only say how old it has become.
struct HealthEntry: TimelineEntry {
    let date: Date
    let health: HeraSnapshot.Health?

    /// It is worked out once a day. Only one that is older than yesterday is no longer how things are.
    var isOlder: Bool { health.map { DayKey(date) - $0.day > 1 } ?? false }
    /// nil when there is no total to show.
    var shown: HeraSnapshot.Health? { health?.value == nil ? nil : health }

    static func sample(at date: Date = Date()) -> HealthEntry {
        HealthEntry(date: date, health: .init(value: 73, body: 80, mind: 68, soul: 69, word: HealthWord(73).title, change: 2, day: DayKey(date)))
    }
}

struct HealthProvider: TimelineProvider {
    func placeholder(in context: Context) -> HealthEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (HealthEntry) -> Void) {
        completion(context.isPreview ? .sample() : HealthEntry(date: Date(), health: WidgetBridge.read()?.health))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HealthEntry>) -> Void) {
        let now = Date(), health = WidgetBridge.read()?.health
        let dates = [now] + (health.map { health in (1...8).map { (health.day + $0).end() } } ?? []).filter { $0 > now }
        completion(Timeline(entries: dates.map { HealthEntry(date: $0, health: health) }, policy: .never))
    }
}

/// `hera://metric/healthScore` from the iPhone's widget, `hera://health` from the watch face: whoever puts it in a widget sets the link.
struct HealthFace: View {
    let entry: HealthEntry

    #if os(iOS)
    @Environment(\.widgetFamily) private var family
    #endif

    var body: some View {
        #if os(watchOS)
        HealthCircularFace(entry: entry)
        #elseif os(macOS)
        HealthSmallFace(entry: entry)
        #else
        if family == .accessoryCircular { HealthCircularFace(entry: entry) } else { HealthSmallFace(entry: entry) }
        #endif
    }
}

/// The three parts around the total. Without a total there is the symbol, so the place isn't empty.
struct HealthCircularFace: View {
    let entry: HealthEntry

    var body: some View {
        GeometryReader { space in
            let size = min(space.size.width, space.size.height)
            Group {
                if let health = entry.shown {
                    HealthRing(health, size: size, line: size * 0.12).opacity(entry.isOlder ? 0.55 : 1).widgetAccentable()
                } else {
                    Image(systemName: MetricID.healthScore.symbol).font(.system(size: size * 0.42)).foregroundStyle(Palette.label)
                        .accessibilityLabel(MetricID.healthScore.title)
                        .accessibilityValue(FaceText.openHera)
                }
            }
            .frame(width: space.size.width, height: space.size.height)
        }
        .privacySensitive(entry.shown != nil)
    }
}

#if !os(watchOS)
/// The ring and its three numbers, each with its symbol.
struct HealthSmallFace: View {
    let entry: HealthEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(MetricID.healthScore.title, systemImage: MetricID.healthScore.symbol)
                .font(.caption.weight(.semibold)).foregroundStyle(Palette.body).lineLimit(1).minimumScaleFactor(0.8).widgetAccentable()
            if let health = entry.shown { numbers(health) } else { nothing }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .privacySensitive(entry.shown != nil)
    }

    private func numbers(_ health: HeraSnapshot.Health) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { space in
                let size = min(space.size.width, space.size.height, 92)
                HealthRing(health, size: size, line: size * 0.11).frame(width: space.size.width, height: space.size.height)
            }
            .opacity(entry.isOlder ? 0.55 : 1)
            if entry.isOlder {
                Text(FaceText.asOf(HeraFormat.relativeDay(health.day, today: DayKey(entry.date))))
                    .font(.caption2).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                HStack(spacing: 0) {
                    small(.body, health.body)
                    Spacer(minLength: 2)
                    small(.mind, health.mind)
                    Spacer(minLength: 2)
                    small(.soul, health.soul)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                // The ring has already said them.
                .accessibilityHidden(true)
            }
        }
    }

    private func small(_ pillar: HealthPillar, _ value: Int?) -> some View {
        HStack(spacing: 2) {
            Image(systemName: pillar.symbol).imageScale(.small).foregroundStyle(pillar.ink).widgetAccentable()
            Text(value.map(String.init) ?? "–").monospacedDigit().foregroundStyle(Palette.text)
        }
        .font(.caption.weight(.semibold))
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            Text(FaceText.openHera).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text)
            Text(tr("Your Health Score then appears here.", "Dann steht hier dein Health Score.")).font(.caption2).foregroundStyle(Palette.label)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
