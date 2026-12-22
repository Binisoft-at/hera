import SwiftUI
import HeraCore

/// How sure the number is, in one line. Opens the page with every value behind it.
struct ConfidenceCard: View {
    let result: BioAgeResult
    let labs: LabHistory

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let level = result.confidenceLevel
        let checks = result.checks(labDays: labs.sampleDays, on: DayKey(Date()))
        let isLarge = typeSize.isAccessibilitySize
        Button { app.open(.confidence) } label: {
            HStack(spacing: Space.medium) {
                // With very large text the words need the whole width.
                if !isLarge { SymbolBadge(symbol: "checkmark.seal.fill", tint: level.tint, size: 40) }
                VStack(alignment: .leading, spacing: 4) {
                    if isLarge { percent }
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { title(level) }
                        VStack(alignment: .leading, spacing: 2) { title(level) }
                    }
                    ConfidenceBar(confidence: result.confidence, tint: level.tint)
                    Text(checks.text).font(.footnote).foregroundStyle(Palette.label)
                }
                Spacer(minLength: Space.small)
                if !isLarge { percent }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(Space.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Shows what is up to date and what is missing", "Zeigt, was aktuell ist und was fehlt"))
    }

    @ViewBuilder private func title(_ level: BioConfidenceLevel) -> some View {
        Text(tr("Confidence", "Sicherheit")).font(.subheadline).foregroundStyle(Palette.label)
        Text(level.title).font(.subheadline.weight(.semibold)).foregroundStyle(level.tint)
    }

    private var percent: some View {
        Text(ConfidenceBar.percent(result.confidence)).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
    }
}

/// Four parts for the four words, filled up to the confidence.
struct ConfidenceBar: View {
    let confidence: Double
    let tint: Color

    /// Ends of the words "too low", "fair", "good" and "high".
    static let parts: [ClosedRange<Double>] = [0...40, 40...60, 60...80, 80...100]

    static func percent(_ value: Double) -> String { HeraFormat.number(value) + tr("%", "\u{00A0}%") }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 3) {
                ForEach(Self.parts, id: \.lowerBound) { part in
                    let width: CGFloat = max(0, (proxy.size.width - 9) * CGFloat(part.upperBound - part.lowerBound) / 100)
                    let share = CGFloat(Geometry.fraction(confidence, part.lowerBound, part.upperBound) ?? 0)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.track)
                        Capsule().fill(tint).frame(width: width * share).opacity(share > 0 ? 1 : 0)
                    }
                    .frame(width: width)
                }
            }
        }
        .frame(height: 6)
        .frame(maxWidth: 220)
        .accessibilityHidden(true)
    }
}

extension LabHistory {
    /// Day of the newest sample of every marker, for the lists about confidence.
    var sampleDays: [String: DayKey] {
        var days: [String: DayKey] = [:]
        // Oldest first, so the newest one stays.
        for report in reports {
            for result in report.results {
                if let id = result.markerId, result.canonical != nil { days[id] = report.day }
            }
        }
        return days
    }
}

/// Where the habits are moving. Only the watch's own values count, so it needs a quarter of data.
struct PaceCard: View {
    let result: BioAgeResult
    /// Weeks with a number so far.
    let weeks: Int

    @State private var isOpen = false

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack {
                    Label(tr("Pace of ageing", "Tempo des Alterns"), systemImage: "speedometer")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.label)
                    Spacer(minLength: Space.small)
                    Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                        Image(systemName: isOpen ? "info.circle.fill" : "info.circle").foregroundStyle(Palette.label)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // As large as a finger without pushing the card apart.
                    .padding(.vertical, -12)
                    .accessibilityLabel(tr("What is the pace?", "Was ist das Tempo?"))
                }
                if let pace = result.pace { value(pace) } else { waiting }
                if isOpen { NoteLine(symbol: "info.circle", text: BioTexts.paceInfo).transition(.opacity) }
            }
        }
    }

    private func value(_ pace: BioPace) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(BioTexts.pace(pace)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            TickGaugeView(value: pace.shown, range: -1...3) { speed in
                if abs(speed - 1) < 0.15 { return Palette.axis }
                return speed < 1 ? Palette.better : Palette.worse
            }
            HStack {
                Text(tr("slower", "langsamer"))
                Spacer()
                Text(tr("with the calendar", "mit dem Kalender"))
                Spacer()
                Text(tr("faster", "schneller"))
            }
            .font(.caption2)
            .foregroundStyle(Palette.axis)
            Text(BioTexts.paceMeaning(pace)).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            let need = BioPace.minimumWeeks, have = min(weeks, need)
            Text(tr("After \(need) weeks you see here where your habits are moving.", "Nach \(need) Wochen siehst du hier, wohin sich deine Gewohnheiten bewegen."))
                .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            ProgressView(value: Double(have), total: Double(need)).tint(Palette.info)
            Text(tr("\(have) of \(need) weeks", "\(have) von \(need) Wochen")).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
        }
    }
}
