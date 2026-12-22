import SwiftUI
import HeraCore

// The cards above the list of lab values.

/// "18 of 22 in range", with one tick per value, and when the last report was.
struct LabSummaryCard: View {
    let overview: LabOverview
    let showOutside: () -> Void

    private var count: LabHistory.Count { overview.history.count }
    private var latest: LabReport? { overview.history.reports.last }

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                headline
                if count.compared > 0 { LabTicks(count: count) }
                if let latest { lastReport(latest) }
                if count.compared > count.inRange {
                    Button(action: showOutside) {
                        Label(tr("Show \(count.compared - count.inRange) outside", "\(count.compared - count.inRange) außerhalb ansehen"), systemImage: "arrow.up.arrow.down")
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(Palette.worse)
                }
            }
        }
    }

    @ViewBuilder private var headline: some View {
        if count.compared > 0 {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(count.inRange)").font(.system(size: 52, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
                        .contentTransition(.numericText())
                    Text(tr("of \(count.compared)", "von \(count.compared)")).font(.title2.weight(.medium)).foregroundStyle(Palette.label)
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text(tr("values are in the range of your report", "Werten liegen im Bereich deines Befunds")).font(.subheadline).foregroundStyle(Palette.body)
            }
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Your reports have no ranges", "Deine Befunde haben keine Bereiche")).font(.headline).foregroundStyle(Palette.text)
                Text(tr("Grey shows the general orientation. Add the range of your lab to see a colour.",
                        "Grau zeigt die allgemeine Orientierung. Trag den Bereich deines Labors ein, dann siehst du eine Farbe."))
                    .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func lastReport(_ report: LabReport) -> some View {
        let day = HeraFormat.relativeDay(report.day, today: overview.today)
        let old = LabFreshness(report.day, today: overview.today).needsRefresh
        return VStack(alignment: .leading, spacing: 2) {
            Text([tr("Last report: \(day)", "Letzter Befund: \(day)"), report.lab].compactMap { $0 }.joined(separator: " · "))
            if old { Text(tr("A new test keeps your picture current.", "Eine neue Abnahme hält dein Bild aktuell.")) }
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One tick per value with a range. The ones outside are taller and orange, at the end.
struct LabTicks: View {
    let count: LabHistory.Count

    var body: some View {
        HStack(spacing: count.compared > 40 ? 2 : 3) {
            ForEach(0..<count.compared, id: \.self) { index in
                Capsule()
                    .fill(index < count.inRange ? Palette.better : Palette.worse)
                    .frame(maxWidth: 12)
                    .frame(height: index < count.inRange ? 22 : 30)
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }
}

/// The first visit: what Hera can do with a report, and three ways in.
struct LabWelcomeCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.large) {
                HStack(spacing: Space.medium) {
                    BuddyFace(mood: .happy, size: 54)
                    Text(tr("Give me a lab report and I'll explain every value.", "Gib mir einen Laborbefund, und ich erkläre dir jeden Wert."))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: Space.small) {
                    point("doc.text.viewfinder", tr("Photo, PDF or text. Hera reads the table and you check it.", "Foto, PDF oder Text. Hera liest die Tabelle, du prüfst sie."))
                    point("chart.xyaxis.line", tr("See how values change from test to test.", "Sieh, wie sich Werte von Abnahme zu Abnahme ändern."))
                    point("lock.fill", tr("Everything is read on your device. The image is not kept.", "Alles wird auf deinem Gerät gelesen. Das Bild wird nicht aufbewahrt."))
                }
                Button { app.open(.labScan) } label: {
                    Label(tr("Read a report", "Befund einlesen"), systemImage: "doc.text.viewfinder").foregroundStyle(Palette.card).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
            }
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 22).accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }
}

/// Every report with date, laboratory and count. The newest first.
struct LabReportsCard: View {
    let history: LabHistory

    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    private var reports: [LabReport] { history.reports.reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Reports", "Befunde"), actionTitle: tr("Read new", "Neu einlesen")) { app.open(.labScan) }
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(showsAll ? reports : Array(reports.prefix(3))) { report in
                        if report.id != reports.first?.id { Hairline().padding(.horizontal, Space.large) }
                        row(report)
                    }
                    if reports.count > 3 {
                        Hairline().padding(.horizontal, Space.large)
                        Button { withAnimation(.snappy) { showsAll.toggle() } } label: {
                            Text(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(reports.count)", "Alle \(reports.count) zeigen"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Palette.accent)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, Space.large)
    }

    private func row(_ report: LabReport) -> some View {
        Button { app.open(.labReport(report.id)) } label: { LabReportRowLabel(report: report, count: history.count(in: report.id)) }
            .buttonStyle(.plain)
    }
}

struct LabReportRowLabel: View {
    let report: LabReport
    let count: LabHistory.Count

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: "testtube.2", tint: ScoreKind.stress.ink)
            VStack(alignment: .leading, spacing: 2) {
                Text(HeraFormat.day(report.day, withYear: true)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text([report.lab, amount].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            if count.compared > 0 {
                Text(verbatim: "\(count.inRange)/\(count.compared)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.body)
                    .accessibilityLabel(count.text)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var amount: String {
        let number = report.results.count
        return number == 1 ? tr("1 value", "1 Wert") : tr("\(number) values", "\(number) Werte")
    }
}

/// What Biological Age still needs from a blood test, as a list to take to the doctor.
struct LabSuggestionsCard: View {
    let overview: LabOverview

    @Environment(AppModel.self) private var app

    var body: some View {
        let missing = overview.missingForBioAge
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                SectionTitle(tr("For your Biological Age", "Für dein biologisches Alter"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        Text(text(missing)).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: Space.small, alignment: .leading)], alignment: .leading, spacing: Space.small) {
                            ForEach(missing) { item in chip(item) }
                        }
                        ShareLink(item: shared(missing)) {
                            Label(tr("Share the list", "Liste teilen"), systemImage: "square.and.arrow.up").font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.accent)
                    }
                }
            }
            .padding(.top, Space.large)
        }
    }

    private func text(_ missing: [LabListItem]) -> String {
        let isOld = missing.contains { $0.latest != nil }
        let what = missing.count == 1 ? tr("One value is missing", "Ein Wert fehlt") : tr("\(missing.count) values are missing", "\(missing.count) Werte fehlen")
        let old = missing.count == 1 ? tr(" or older than a year.", " oder ist älter als ein Jahr.") : tr(" or older than a year.", " oder sind älter als ein Jahr.")
        return what + (isOld ? old : ".") + " " + tr("Ask about them at your next blood test. All from one sample works best.",
                                     "Frag bei deiner nächsten Blutabnahme danach. Am besten alle aus einer Abnahme.")
    }

    private func shared(_ missing: [LabListItem]) -> String {
        tr("Values for my next blood test:", "Werte für meine nächste Blutabnahme:") + "\n" + missing.map { "• " + $0.marker.name }.joined(separator: "\n")
    }

    private func chip(_ item: LabListItem) -> some View {
        Button { app.open(.biomarker(item.id)) } label: {
            HStack(spacing: 6) {
                Image(systemName: item.latest == nil ? "plus.circle" : "arrow.clockwise.circle").foregroundStyle(Palette.accent)
                Text(item.marker.name).foregroundStyle(Palette.text).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.raised, in: .rect(cornerRadius: 12, style: .continuous))
        }
        .pressable()
        .accessibilityHint(item.latest == nil ? tr("Not measured yet", "Noch nicht gemessen") : item.freshness.text ?? "")
    }
}

/// Tests Hera has no page for. They are kept as printed and can get a marker in their report.
struct LabUnknownCard: View {
    let points: [LabPoint]

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Other tests", "Andere Tests"), detail: tr("Kept as printed. Open the report to give them a marker.",
                                                                       "So gespeichert wie gedruckt. Im Befund kannst du sie zuordnen."))
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(points) { point in
                        if point.id != points.first?.id { Hairline().padding(.horizontal, Space.large) }
                        Button { app.open(.labReport(point.reportId)) } label: {
                            ValueRow(title: point.result.printedName, value: point.result.shownValue(of: nil), note: HeraFormat.day(point.day, withYear: true))
                                .padding(.horizontal, Space.large)
                                .padding(.vertical, 6)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, Space.large)
    }
}
