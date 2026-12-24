import SwiftUI
import HeraCore

extension AppModel {
    func openTodaysJournal() {
        day = journalToday
        show(.journal)
    }
}

/// Below the history of alcohol: the same days as drinks a week in the person's own glass, and the way to the question about today.
struct AlcoholWeek: View {
    /// Grams a day over the days with an entry in the chart. nil without any.
    let average: Double?

    @Environment(AppModel.self) private var app

    var body: some View {
        Hairline()
        if let average, let drinks = Alcohol.drinks(grams: average * 7, gramsPerDrink: app.store.person.gramsPerDrink) {
            ValueRow(title: tr("Ø in this time", "Ø in dieser Zeit"), value: Alcohol.weekText(drinks: drinks),
                     note: note(average * 7), spokenTitle: tr("In this time, on average", "In dieser Zeit im Schnitt"))
        }
        Button { app.openTodaysJournal() } label: {
            Label(tr("Open today's journal", "Heutiges Journal öffnen"), systemImage: "book.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Counted like in the Biological Age, but over the days of the chart. The card further down says which weeks it takes.
    private func note(_ grams: Double) -> String {
        let text = HeraFormat.number(grams)
        return tr("\(text)\u{00A0}g of pure alcohol. Only days with an entry count.", "\(text)\u{00A0}g reiner Alkohol. Nur Tage mit einem Eintrag zählen.")
    }
}
