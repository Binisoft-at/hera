import SwiftUI
import HeraCore

/// The lab values in short: how many are in range, the last report, and the way to add one.
struct LabSummary: View {
    let labs: LabHistory
    /// Values that look like a typing error or another unit.
    let rejected: [BioRejectedValue]

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            title
            if labs.reports.isEmpty { empty } else { card }
            starred
        }
    }

    /// The values with a star, a few at most. The rest is one tap away in the list.
    @ViewBuilder private var starred: some View {
        let ids = app.store.layout.labFavourites
        if !ids.isEmpty {
            let items = app.labOverview().starred(ids)
            if !items.isEmpty { LabRows(items: Array(items.prefix(LabOverview.starredLimit)), favourites: Set(ids)) }
            if items.count > LabOverview.starredLimit {
                Button(tr("Show all \(items.count) favourites", "Alle \(items.count) Favoriten zeigen")) { app.open(.biomarkers) }
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 44)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder private var title: some View {
        if app.health.isMirror || labs.reports.isEmpty {
            SectionTitle(tr("Lab values", "Laborwerte"))
        } else {
            SectionTitle(tr("Lab values", "Laborwerte"), actionTitle: tr("Read a report", "Befund einlesen")) { app.open(.labScan) }
        }
    }

    private var empty: some View {
        HeraCard {
            EmptyHint(symbol: "testtube.2",
                      title: tr("No blood test yet", "Noch kein Blutbefund"),
                      message: tr("Nine common blood values make your Biological Age much surer. Take a photo of your report or choose the PDF.",
                                  "Neun übliche Blutwerte machen dein biologisches Alter viel sicherer. Fotografier deinen Befund oder nimm das PDF."),
                      actionTitle: app.health.isMirror ? nil : tr("Read a report", "Befund einlesen"),
                      action: app.health.isMirror ? nil : { app.open(.labScan) })
        }
    }

    private var card: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                overview
                if let report = labs.reports.last {
                    Hairline()
                    last(report)
                }
                ForEach(rejected, id: \.marker) { value in
                    Hairline()
                    check(value)
                }
            }
        }
    }

    private var overview: some View {
        let count = labs.count
        return Button { app.open(.biomarkers) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "drop.fill")
                VStack(alignment: .leading, spacing: 5) {
                    Text(headline(count)).font(.headline).foregroundStyle(Palette.text)
                    if count.compared > 0 {
                        SegmentBar(share: Double(count.inRange) / Double(count.compared), tint: Palette.better, segments: 20).frame(maxWidth: 220)
                    }
                    Text(note(count)).font(.footnote).foregroundStyle(Palette.label)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Shows all lab values", "Zeigt alle Laborwerte"))
    }

    /// Only ranges printed on the report count. Without them it says how many values there are.
    private func headline(_ count: LabHistory.Count) -> String {
        let markers = labs.markers.count
        return count.compared > 0 ? count.text : markers == 1 ? tr("1 value", "1 Wert") : tr("\(markers) values", "\(markers) Werte")
    }

    private func note(_ count: LabHistory.Count) -> String {
        count.compared > 0 ? tr("The newest value of each test, by the ranges on your reports", "Der neueste Wert jedes Tests, nach den Bereichen in deinen Befunden")
            : tr("Your reports print no ranges to compare with", "Auf deinen Befunden stehen keine Bereiche zum Vergleichen")
    }

    private func last(_ report: LabReport) -> some View {
        Button { app.open(.labReport(report.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "doc.text", tint: Palette.info)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Last report", "Letzter Befund")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(subtitle(report)).font(.footnote).foregroundStyle(Palette.label)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func subtitle(_ report: LabReport) -> String {
        let count = report.results.count
        let day = HeraFormat.day(report.day, withYear: true)
        let values = count == 1 ? tr("1\u{00A0}value", "1\u{00A0}Wert") : tr("\(count)\u{00A0}values", "\(count)\u{00A0}Werte")
        return [day, report.lab ?? "", values].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func check(_ value: BioRejectedValue) -> some View {
        Button { app.open(.biomarker(labs.engine.library[value.marker]?.cardId ?? value.marker)) } label: {
            NoteLine(symbol: "exclamationmark.circle", text: BioTexts.rejected(value, name: labs.engine.library[value.marker]?.name ?? value.marker), tint: Palette.info)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
