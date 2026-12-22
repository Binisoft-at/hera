import SwiftUI
import BinisoftKit
import HeraCore

/// How sure the Biological Age is: the half circle, what would raise it most, and every value with its state and the step that helps.
struct ConfidenceView: View {
    @Environment(AppModel.self) private var app
    @State private var isRulesShown = false

    var body: some View {
        HeraPage(spacing: Space.section) {
            if app.health.phase == .starting {
                BioPlaceholder()
            } else if let result = app.health.bioAge.result(on: app.day) ?? app.health.currentBioAge {
                content(result)
            } else if app.health.isCalculating {
                HeraCard { CalculatingNote(progress: app.health.progress) }
            } else {
                HeraCard {
                    EmptyHint(symbol: "checkmark.seal", title: tr("Nothing to judge yet", "Noch nichts zu beurteilen"),
                              message: tr("As soon as Hera has some of your data, you see here how sure the number is.",
                                          "Sobald Hera ein paar Daten von dir hat, siehst du hier, wie sicher die Zahl ist."),
                              actionTitle: app.health.isMirror ? nil : tr("Answer questions", "Fragen beantworten"),
                              action: app.health.isMirror ? nil : { app.open(.questionnaire) }, hera: .uncertain)
                }
            }
        }
        .respectsReduceMotion()
        .navigationTitle(tr("Confidence", "Sicherheit"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("How this works", "So funktioniert das"), systemImage: "info.circle") { isRulesShown = true }
            }
        }
        .sheet(isPresented: $isRulesShown) { ConfidenceRules() }
    }

    @ViewBuilder private func content(_ result: BioAgeResult) -> some View {
        let checks = result.checks(labDays: app.store.labHistory.sampleDays, on: DayKey(Date()))
        overview(result, checks)
        if !result.gaps.isEmpty { best(result) }
        ForEach(BioCheckArea.allCases) { area in
            ConfidenceList(area: area, checks: checks.filter { $0.area == area })
        }
        Button { isRulesShown = true } label: {
            Label(tr("When is a value up to date?", "Wann ist ein Wert aktuell?"), systemImage: "info.circle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func overview(_ result: BioAgeResult, _ checks: [BioCheck]) -> some View {
        let level = result.confidenceLevel
        return HeraCard {
            VStack(spacing: Space.medium) {
                ConfidenceArc(confidence: result.confidence, level: level)
                Text(checks.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.body).monospacedDigit()
                Text(meaning(level)).font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// The sentence of the guide for this word.
    private func meaning(_ level: BioConfidenceLevel) -> String {
        StatusTopic.biologicalAgeConfidence.words.first { $0.word.text == level.title }?.meaning.text ?? ""
    }

    private func best(_ result: BioAgeResult) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What makes the number surer", "Was die Zahl sicherer macht"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(result.gaps.prefix(3)) { gap in GapRow(gap: gap) }
                }
            }
        }
    }
}

/// Half a circle in four parts, one for each word. The part of the present word is lit up to the marker.
struct ConfidenceArc: View {
    let confidence: Double
    let level: BioConfidenceLevel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 46

    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .bottom) {
                arc
                VStack(spacing: 6) {
                    Text(ConfidenceBar.percent(confidence))
                        // Grows with large text, but only as far as the half circle has room.
                        .font(.system(size: min(numberSize, 54), weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.text)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Pill(text: level.title, symbol: "checkmark.seal.fill", tint: level.tint)
                }
                .padding(.bottom, 2)
            }
            HStack {
                Text(verbatim: "0")
                Spacer()
                Text(verbatim: "100")
            }
            .font(.caption2)
            .foregroundStyle(Palette.axis)
            .padding(.horizontal, 6)
        }
        .frame(maxWidth: 270)
        .onAppear { move(to: confidence) }
        .onChange(of: confidence) { _, new in move(to: new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Confidence", "Sicherheit"))
        .accessibilityValue(ConfidenceBar.percent(confidence) + ", " + level.title)
    }

    private func move(to value: Double) {
        guard !reduceMotion else { shown = value; return }
        withAnimation(.smooth(duration: Motion.gesture)) { shown = value }
    }

    private var arc: some View {
        ZStack {
            ForEach(ConfidenceBar.parts, id: \.lowerBound) { part in
                HalfRing(from: part.lowerBound + 0.8, to: part.upperBound - 0.8).stroke(Palette.track, style: stroke)
                HalfRing(from: part.lowerBound + 0.8, to: part.upperBound - 0.8, limit: shown).stroke(level.tint, style: stroke)
            }
            HalfRingMarker(at: shown).stroke(Palette.text, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .aspectRatio(2, contentMode: .fit)
    }

    private var stroke: StrokeStyle { StrokeStyle(lineWidth: 14, lineCap: .butt) }
}

/// A piece of the half circle between two percentages, never beyond `limit`.
private struct HalfRing: Shape {
    var from: Double
    var to: Double
    var limit = 100.0

    var animatableData: Double {
        get { limit }
        set { limit = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let end = min(to, limit)
        var path = Path()
        guard end > from else { return path }
        let radius = min(rect.width / 2, rect.height) - 10
        path.addArc(center: CGPoint(x: rect.midX, y: rect.maxY), radius: radius, startAngle: .degrees(180 + from * 1.8), endAngle: .degrees(180 + end * 1.8), clockwise: false)
        return path
    }
}

private struct HalfRingMarker: Shape {
    var at: Double

    var animatableData: Double {
        get { at }
        set { at = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radians = (180 + min(max(at, 0), 100) * 1.8) * Double.pi / 180
        let radius = Double(min(rect.width / 2, rect.height)) - 10
        func point(_ distance: Double) -> CGPoint {
            CGPoint(x: Double(rect.midX) + cos(radians) * distance, y: Double(rect.maxY) + sin(radians) * distance)
        }
        var path = Path()
        path.move(to: point(radius - 12))
        path.addLine(to: point(radius + 10))
        return path
    }
}
