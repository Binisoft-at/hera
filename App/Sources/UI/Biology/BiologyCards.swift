import SwiftUI
import HeraCore

/// How sure the number is, and the two things that would make it surer. Opens the page with every value behind it.
struct ConfidenceCard: View {
    let result: BioAgeResult
    let labs: LabHistory

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Button { app.open(.confidence) } label: { sum.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(tr("Shows what is up to date and what is missing", "Zeigt, was aktuell ist und was fehlt"))
                if !result.gaps.isEmpty {
                    Hairline()
                    ForEach(result.gaps.prefix(2)) { gap in GapRow(gap: gap) }
                }
            }
        }
    }

    private var sum: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.small) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        words
                        Spacer(minLength: Space.medium)
                        checks
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        words
                        checks
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            ConfidenceBar(confidence: result.confidence, tint: result.confidenceLevel.fill)
        }
    }

    @ViewBuilder private var words: some View {
        Text(ConfidenceBar.percent(result.confidence)).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
        Text(result.confidenceLevel.title).font(.subheadline.weight(.semibold)).foregroundStyle(result.confidenceLevel.tint)
    }

    private var checks: some View {
        ShortText(result.checks(labDays: labs.sampleDays, on: DayKey(Date())).text).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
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
        .frame(height: 8)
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
