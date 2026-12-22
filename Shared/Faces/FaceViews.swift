import SwiftUI
import WidgetKit
import HeraCore

/// One ring with its number: Lock Screen and watch face.
struct CircularFace: View {
    let entry: FaceEntry

    var body: some View {
        let result = entry.result(entry.kind)
        Gauge(value: result.value ?? 0, in: 0...100) {
            Image(systemName: entry.kind.symbol)
        } currentValueLabel: {
            Text(result.rounded.map(String.init) ?? "–")
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(Gradient(colors: entry.kind.gradient))
        .privacySensitive()
        .widgetURL(FaceLink.url(entry.kind))
        .accessibilityLabel(entry.kind.title)
        .accessibilityValue(entry.kind.metric.text(result.value))
    }
}

/// Three numbers with small bars.
struct RectangularFace: View {
    let entry: FaceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach([ScoreKind.recovery, .strain, .sleep]) { kind in
                let result = entry.result(kind)
                HStack(spacing: 6) {
                    Image(systemName: kind.symbol).font(.caption2).frame(width: 14).foregroundStyle(kind.ink).widgetAccentable()
                    Gauge(value: result.value ?? 0, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(Gradient(colors: kind.gradient))
                    Text(result.rounded.map(String.init) ?? "–").font(.caption.weight(.semibold).monospacedDigit()).frame(width: 26, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.title)
                .accessibilityValue(kind.metric.text(result.value))
            }
        }
        .privacySensitive()
        .widgetURL(FaceLink.url(.recovery))
    }
}

struct InlineFace: View {
    let entry: FaceEntry

    var body: some View {
        let recovery = entry.result(.recovery).rounded.map(String.init) ?? "–"
        let strain = entry.result(.strain).rounded.map(String.init) ?? "–"
        Label("\(ScoreKind.recovery.title) \(recovery) · \(ScoreKind.strain.title) \(strain)", systemImage: ScoreKind.recovery.symbol)
            .privacySensitive()
            .widgetURL(FaceLink.url(.recovery))
    }
}

enum FaceLink {
    static func url(_ kind: ScoreKind) -> URL? {
        #if os(watchOS)
        URL(string: kind == .energy || kind == .stress ? "hera://energy" : "hera://scores")
        #else
        URL(string: "hera://score/\(kind.rawValue)")
        #endif
    }
}
