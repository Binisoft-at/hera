import SwiftUI
import HeraCore

extension HeartZone {
    /// "2 · Moderate" in lists. Texts speak of "zone 2", so the number belongs to the name.
    var rowTitle: String { "\(rawValue) · \(title)" }
}

/// Minutes in each heart rate zone as horizontal bars.
struct ZoneBars: View {
    /// Zones 0…5 in minutes.
    let minutes: [Double]
    let names: [String]

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Both columns grow with the text. With very large text the bar gets a line of its own.
    @ScaledMetric(relativeTo: .caption) private var nameWidth: CGFloat = 112
    @ScaledMetric(relativeTo: .caption) private var amountWidth: CGFloat = 56

    var body: some View {
        let most = max(minutes.max() ?? 0, 1)
        VStack(spacing: Space.small) {
            ForEach(Array(minutes.enumerated().reversed()), id: \.offset) { index, value in
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: Space.small) {
                                name(index)
                                Spacer(minLength: 0)
                                amount(value)
                            }
                            bar(index, value, most)
                        }
                    } else {
                        HStack(spacing: Space.small) {
                            name(index).frame(width: nameWidth, alignment: .leading)
                            bar(index, value, most)
                            amount(value).frame(width: amountWidth, alignment: .trailing)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func name(_ index: Int) -> some View {
        ShortText(index < names.count ? names[index] : "").font(.caption).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func amount(_ value: Double) -> some View {
        Text(HeraFormat.duration(minutes: value)).font(.caption.weight(.semibold)).foregroundStyle(Palette.body).monospacedDigit().lineLimit(1)
    }

    private func bar(_ index: Int, _ value: Double, _ most: Double) -> some View {
        GeometryReader { proxy in
            // A zone without a single minute has no bar.
            if value >= 0.5 {
                Capsule().fill(Palette.zones[min(index, Palette.zones.count - 1)])
                    .frame(width: max(4, proxy.size.width * value / most))
            }
        }
        .frame(height: 10)
    }
}
