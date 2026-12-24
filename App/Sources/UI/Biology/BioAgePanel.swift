import SwiftUI
import HeraCore

/// The body of the detail page about the Biological Age: the number, how it moved, why, what would help, and how sure it is.
struct BioAgePanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Kept as it was when "Share" was tapped, so the picture that is sent is the one on the screen.
    @State private var picture: BioAgePicture?

    var body: some View {
        let stored = app.health.bioAge.result(on: app.day)
        let result = AppModel.demoBioAge.flatMap { change in stored.map(change) } ?? stored
        VStack(alignment: .leading, spacing: Space.section) {
            if app.health.phase == .starting {
                BioPlaceholder()
            } else if let result {
                if result.isUrgent {
                    UrgentPressureCard()
                } else if result.hasNumber {
                    number(result)
                } else {
                    BioMissingCard(result: result)
                }
            } else if app.health.isCalculating || app.health.isFirstLook {
                BioPlaceholder()
            } else {
                HeraCard {
                    EmptyHint(symbol: "hourglass", title: tr("No number yet", "Noch keine Zahl"),
                              message: tr("Wear a watch or a ring for two weeks, or enter your nights yourself, and answer a few questions.",
                                          "Trag zwei Wochen lang Uhr oder Ring, oder trag deine Nächte selbst ein, und beantworte ein paar Fragen."),
                              actionTitle: app.health.isMirror ? nil : tr("Answer questions", "Fragen beantworten"),
                              action: app.health.isMirror ? nil : { app.open(.questionnaire) }, hera: .uncertain)
                }
            }
            method
        }
        .respectsReduceMotion()
        .sheet(item: $picture) { picture in ShareBioAgeSheet(picture: picture) }
    }

    @ViewBuilder private func number(_ result: BioAgeResult) -> some View {
        let before = app.health.bioAge.previous(to: result)
        hero(result, before)
        BioTrendSection(result: result)
        if let before { BioChangeSection(result: result, before: before) }
        BioBalanceSection(result: result)
        BioLeverSection(result: result)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Confidence", "Sicherheit"))
            ConfidenceCard(result: result, labs: app.store.labHistory)
        }
        BioNoteSection(result: result)
    }

    // MARK: Hero

    private func hero(_ result: BioAgeResult, _ before: BioAgeResult?) -> some View {
        let change = before.flatMap { result.change(since: $0) }, changeText = before.flatMap { result.changeText(since: $0) }
        let facts = BioAgeFacts(result: result, weeks: app.health.bioAge.weeks(until: result))
        return HeraCard {
            VStack(spacing: Space.large) {
                stand(result)
                ViewThatFits(in: .horizontal) {
                    if !typeSize.isAccessibilitySize {
                        HStack(spacing: 28) {
                            AgeRingView(ring: AgeRing(result), number: result.rounded, ownAge: result.ownAgeText)
                            VStack(alignment: .leading, spacing: Space.large) {
                                BioAgeWords(result: result, change: change, changeText: changeText, alignment: .leading, font: .title.weight(.semibold))
                                Hairline()
                                facts
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minWidth: 560)
                    }
                    VStack(spacing: Space.large) {
                        BioAgeHeadline(result: result, change: change, changeText: changeText)
                        Hairline()
                        facts
                    }
                }
            }
        }
        .animation(.snappy, value: app.health.version)
    }

    private func stand(_ result: BioAgeResult) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(result.standText(isToday: app.isToday)).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                if !app.isToday { ShowTodayButton() }
            }
            Spacer(minLength: Space.medium)
            if let new = BioAgePicture(result) {
                Button { picture = new } label: {
                    Image(systemName: "square.and.arrow.up").font(.body.weight(.medium)).foregroundStyle(Palette.accent)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                // As large as a finger without pushing the card apart.
                .padding(.horizontal, -12).padding(.top, -14).padding(.bottom, -10)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityLabel(tr("Share", "Teilen"))
            }
        }
    }

    // MARK: Method

    /// Everything about the method is one page of the guide.
    private var method: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Button { app.open(.guideTopic(.score(.biologicalAge))) } label: {
                RowCard {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: "function")
                        Text(tr("How I calculate this", "So rechne ich")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Spacer(minLength: Space.small)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
                    }
                    .frame(minHeight: 36)
                }
            }
            .pressable()
            .accessibilityElement(children: .combine)
            Text(BioTexts.limits).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
        }
    }
}

/// What moved the number since the last one, value by value.
struct BioChangeSection: View {
    let result: BioAgeResult
    let before: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let changes = result.changes(since: before)
        // The number itself already says "as last week".
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("What changed", "Was sich geändert hat"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(changes.prefix(6)) { change in
                            Button { app.open(change.row.place(in: result)) } label: { line(change) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func line(_ change: BioChange) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: change.row.item.id.symbol, tint: YearsText.color(change.years))
            VStack(alignment: .leading, spacing: 2) {
                Text(change.row.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(change.text(gramsPerDrink: app.store.person.gramsPerDrink)).font(.footnote).foregroundStyle(Palette.label)
                if typeSize.isAccessibilitySize { YearsText(years: change.years) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            if !typeSize.isAccessibilitySize { YearsText(years: change.years) }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The engine's own levers: realistic steps, each calculated through the whole model.
struct BioLeverSection: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var levers: [BioImprovement] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if !levers.isEmpty {
                SectionTitle(tr("What would help most", "Was am meisten bringt"),
                             detail: tr("A comparison between groups of people, not a promise.", "Ein Vergleich zwischen Gruppen von Menschen, kein Versprechen."))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(levers) { lever in line(lever) }
                    }
                }
            }
        }
        .task(id: app.health.key(result)) { levers = BioAgeEngine.improvements(for: result) }
    }

    private func line(_ lever: BioImprovement) -> some View {
        Button { open(lever) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: lever.item.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lever.text(gramsPerDrink: app.store.person.gramsPerDrink)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if typeSize.isAccessibilitySize { effect(lever) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                if !typeSize.isAccessibilitySize { effect(lever) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func effect(_ lever: BioImprovement) -> some View {
        Text("≈ " + BioTexts.shortYears(lever.years)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.better).monospacedDigit()
            .lineLimit(1).fixedSize()
            .accessibilityLabel(BioTexts.effect(lever))
    }

    private func open(_ lever: BioImprovement) {
        guard let row = result.groups.flatMap({ result.rows(in: $0) }).first(where: { $0.item.id == lever.item }) else { return }
        app.open(row.place(in: result))
    }
}

/// Things worth knowing about this number: notes of the engine, and values that are shown but don't count.
struct BioNoteSection: View {
    let result: BioAgeResult

    var body: some View {
        if !result.notes.isEmpty || !result.shown.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Good to know", "Gut zu wissen"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(result.notes, id: \.self) { note in NoteLine(symbol: "info.circle", text: note.text) }
                        ForEach(result.shown) { value in shown(value) }
                    }
                }
            }
        }
    }

    private func shown(_ value: BioShownValue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ValueRow(title: value.id.title, value: (value.id == .hrv ? MetricID.hrv : MetricID.diastolic).text(value.value))
            Text(value.id.reason).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
    }
}
