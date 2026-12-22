import SwiftUI
import BinisoftKit
import HeraCore

/// Typing in a value: first what was measured, then the number and the day. Opened with a metric it starts at the number.
struct MeasurementEditor: View {
    let metric: MetricID?

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var kind: MeasurementKind?
    @State private var isLoaded = false

    var body: some View {
        Group {
            if app.health.isMirror {
                HeraPage { HeraCard { MirrorHint() } }
            } else if let kind {
                MeasurementForm(kind: kind) { withAnimation(reduceMotion ? nil : .snappy) { self.kind = nil } }
                    .id(kind.id)
                    .transition(.opacity)
            } else {
                MeasurementChooser { chosen in withAnimation(reduceMotion ? nil : .snappy) { kind = chosen } }
                    .transition(.opacity)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .respectsReduceMotion()
        .navigationTitle(kind?.title ?? tr("New measurement", "Neue Messung"))
        .inlineNavigationTitle()
        .onAppear {
            guard !isLoaded else { return }
            isLoaded = true
            kind = MeasurementKind.kind(for: metric)
        }
    }
}

extension HealthCenter {
    /// The newest numbers of a kind on or before a day. For blood pressure both from the same day.
    func latest(_ kind: MeasurementKind, on day: DayKey) -> (day: DayKey, values: [Double?])? {
        guard let first = self[kind.metric].latest(on: day) else { return nil }
        return (first.day, kind.fields.map { self[$0.metric][first.day] })
    }
}

extension MeasurementKind {
    /// "122/78 mmHg" or "82.4 kg".
    func text(_ values: [Double?]) -> String {
        let known = zip(fields, values).compactMap { field, value in value.map { (field: field, value: $0) } }
        guard known.count > 1 else { return known.first.map { $0.field.text($0.value) } ?? "–" }
        return known.map { $0.field.metric.text($0.value, withUnit: false) }.joined(separator: "/") + "\u{00A0}" + metric.shownUnit
    }
}

/// Everything that can be typed in, with the last value, so the page also answers "when did I last measure?".
private struct MeasurementChooser: View {
    let choose: (MeasurementKind) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 150), spacing: Space.medium, alignment: .top)]
    }

    var body: some View {
        HeraPage(spacing: Space.large) {
            Text(tr("What did you measure?", "Was hast du gemessen?")).font(.title2.weight(.bold)).foregroundStyle(Palette.text).padding(.top, Space.medium)
            LazyVGrid(columns: columns, spacing: Space.medium) {
                ForEach(MeasurementKind.all) { kind in tile(kind) }
            }
            NoteLine(symbol: "applewatch", text: tr("Values from your watch and your apps arrive by themselves through Apple Health.",
                                                   "Werte von deiner Uhr und deinen Apps kommen über Apple Health von selbst."))
        }
    }

    private func tile(_ kind: MeasurementKind) -> some View {
        let latest = app.health.latest(kind, on: DayKey(Date()))
        return Button { choose(kind) } label: {
            VStack(alignment: .leading, spacing: 5) {
                SymbolBadge(symbol: kind.symbol, tint: kind.metric.tint)
                Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                if let latest {
                    Text(kind.text(latest.values)).font(.footnote.weight(.medium)).foregroundStyle(Palette.body).monospacedDigit()
                    Text(HeraFormat.relativeDay(latest.day, today: DayKey(Date()))).font(.caption).foregroundStyle(Palette.label)
                } else {
                    Text(tr("No value yet", "Noch kein Wert")).font(.footnote).foregroundStyle(Palette.label)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(Space.medium)
            // As high as its neighbour, with or without a last value.
            .frame(maxWidth: .infinity, minHeight: 126, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
