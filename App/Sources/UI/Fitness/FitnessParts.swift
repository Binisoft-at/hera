import SwiftUI
import HeraCore

/// The days behind the totals and lines on the Fitness page.
enum FitnessSpan: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 28

    var id: Int { rawValue }
    var days: Int { rawValue }

    var title: String {
        switch self {
        case .week: tr("7 days", "7 Tage")
        case .month: tr("4 weeks", "4 Wochen")
        }
    }
}

/// Two cards next to each other on the iPhone, more on a wide window, one below the other with very large text.
struct FitnessGrid<Content: View>: View {
    var minimum: CGFloat = 156
    @ViewBuilder var content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Space.medium) { content }
    }

    private var columns: [GridItem] {
        let width: CGFloat = typeSize.isAccessibilitySize ? 300 : minimum
        return [GridItem(.adaptive(minimum: width), spacing: Space.medium, alignment: .top)]
    }
}

/// Name of a card with the small arrow that says "there is more behind it".
struct FitnessCardTitle: View {
    let title: String
    let symbol: String
    let tint: Color
    var showsArrow = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(tint)
            Text(title).foregroundStyle(Palette.body).lineLimit(2)
            Spacer(minLength: 0)
            if showsArrow { Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.label) }
        }
        .font(.footnote.weight(.medium))
        .multilineTextAlignment(.leading)
    }
}

/// A small "i" that explains a number in two or three sentences.
struct FitnessInfoButton: View {
    let info: LoadInfo
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "info.circle")
                .font(.subheadline)
                .foregroundStyle(Palette.label)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("What is \(info.title)?", "Was ist „\(info.title)“?"))
        .popover(isPresented: $isShown) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(info.title).font(.headline).foregroundStyle(Palette.text)
                    Text(info.text).font(.subheadline).foregroundStyle(Palette.body)
                }
                .padding(Space.large)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minWidth: 260, idealWidth: 320, maxWidth: 380)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// The sum so far as a line with a bright end, and the period before as a faint one behind it.
struct FitnessTotalLine: View {
    let total: RunningTotal
    let colors: [Color]

    var body: some View {
        Canvas { context, size in
            let top = max(total.total, total.previousTotal ?? 0, 0.0001)
            let inset: CGFloat = 5
            func path(_ values: [Double]) -> Path {
                var path = Path()
                for (index, value) in values.enumerated() {
                    let point = place(index, value, count: values.count, top: top, size: size, inset: inset)
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                return path
            }
            if let previous = total.previous, previous.count > 1 {
                context.stroke(path(previous), with: .color(Palette.track), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            guard total.current.count > 1 else { return }
            let gradient = Gradient(colors: colors)
            context.stroke(path(total.current), with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                           style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            let end = place(total.current.count - 1, total.total, count: total.current.count, top: top, size: size, inset: inset)
            let color = colors.last ?? Palette.label
            context.fill(circle(end, 5), with: .color(color.opacity(0.28)))
            context.fill(circle(end, 3), with: .color(color))
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }

    private func place(_ index: Int, _ value: Double, count: Int, top: Double, size: CGSize, inset: CGFloat) -> CGPoint {
        let x = inset + (size.width - 2 * inset) * CGFloat(index) / CGFloat(max(count - 1, 1))
        let y = inset + (size.height - 2 * inset) * CGFloat(1 - value / top)
        return CGPoint(x: x, y: y)
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

/// A number added up over the chosen days: value, what changed, and the line. Opens the metric's page.
struct FitnessTotalCard: View {
    let metric: MetricID
    let span: FitnessSpan
    /// Another name than the metric's, for example "Sets".
    var title: String?

    @Environment(AppModel.self) private var app

    var body: some View {
        let total = RunningTotal(app.health[metric], metric: metric, endingOn: app.day, days: span.days)
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                FitnessCardTitle(title: title ?? metric.title, symbol: metric.symbol, tint: metric.tint)
                Text(total.map { text($0.total) } ?? "–")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(total == nil ? Palette.label : Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                note(total).font(.caption).foregroundStyle(Palette.label).lineLimit(2)
                Group {
                    if let total { FitnessTotalLine(total: total, colors: metric.gradient) } else { Color.clear.frame(height: 44) }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(Space.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(metric)
        .animation(.snappy, value: span)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Opens the history", "Öffnet den Verlauf"))
    }

    private func text(_ value: Double) -> String { metric == .liftedVolume ? HeraFormat.lifted(kilograms: value) : metric.text(value) }

    @ViewBuilder private func note(_ total: RunningTotal?) -> some View {
        if let delta = total?.changeDelta {
            DeltaLabel(delta: delta)
        } else if total != nil {
            Text(tr("In \(span.title)", "In \(span == .week ? "7 Tagen" : "4 Wochen")"))
        } else if app.health.isPreparing {
            ShortText("…")
        } else {
            Text(tr("Nothing recorded in these days", "In diesen Tagen nichts aufgezeichnet"))
        }
    }
}

/// Grey shapes in the size of the real cards while a day is read.
struct FitnessPlaceholder: View {
    var height: CGFloat = 120

    var body: some View {
        RoundedRectangle(cornerRadius: Space.corner, style: .continuous)
            .fill(Palette.card)
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Capsule().fill(Palette.raised).frame(width: 150, height: 16)
                    Capsule().fill(Palette.raised).frame(width: 96, height: 12)
                }
                .padding(Space.large)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Loading", "Wird geladen"))
    }
}
