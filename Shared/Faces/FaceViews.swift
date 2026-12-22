import SwiftUI
import WidgetKit
import HeraCore

/// One ring with its number and the symbol of the score: Lock Screen and watch face. Without the symbol nobody could tell two of them apart
/// on a tinted face.
struct CircularFace: View {
    let entry: FaceEntry

    var body: some View {
        let result = entry.result(entry.kind)
        GeometryReader { space in
            let size = min(space.size.width, space.size.height)
            Gauge(value: result.value ?? 0, in: 0...100) {
                Image(systemName: entry.kind.symbol)
            } currentValueLabel: {
                VStack(spacing: 0) {
                    Text(result.rounded.map(String.init) ?? "–").font(.system(size: size * 0.31, weight: .semibold, design: .rounded))
                    Image(systemName: entry.kind.symbol).font(.system(size: size * 0.17, weight: .semibold)).foregroundStyle(entry.kind.ink)
                }
                .fixedSize()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(Gradient(colors: entry.kind.gradient))
            .frame(width: space.size.width, height: space.size.height)
        }
        .privacySensitive()
        .widgetURL(FaceLink.url(entry.kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.kind.title)
        .accessibilityValue(entry.kind.metric.text(result.value))
    }
}

/// Three scores by name, each with a small bar and its number.
struct RectangularFace: View {
    let entry: FaceEntry
    #if os(watchOS)
    private static let font = Font.footnote
    #else
    private static let font = Font.caption
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach([ScoreKind.recovery, .strain, .sleep]) { kind in
                let result = entry.result(kind)
                HStack(spacing: 6) {
                    Text(kind.title).font(Self.font.weight(.semibold)).foregroundStyle(kind.ink).widgetAccentable().frame(width: 62, alignment: .leading)
                    Gauge(value: result.value ?? 0, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(Gradient(colors: kind.gradient))
                    Text(result.rounded.map(String.init) ?? "–").font(Self.font.weight(.semibold).monospacedDigit()).frame(width: 26, alignment: .trailing)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.title)
                .accessibilityValue(kind.metric.text(result.value))
            }
        }
        .privacySensitive()
        .widgetURL(FaceLink.url(.recovery))
    }
}

/// One line above the clock. Next to a long date there is only room for the first number.
struct InlineFace: View {
    let entry: FaceEntry

    var body: some View {
        ViewThatFits {
            label("\(text(.recovery)) · \(text(.strain))")
            label(text(.recovery))
        }
        .privacySensitive()
        .widgetURL(FaceLink.url(.recovery))
    }

    private func label(_ text: String) -> some View { Label(text, systemImage: ScoreKind.recovery.symbol) }
    private func text(_ kind: ScoreKind) -> String { "\(kind.title) \(entry.result(kind).rounded.map(String.init) ?? "–")" }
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
