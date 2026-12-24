import SwiftUI
import HeraCore

/// The Biology tab: the Biological Age and what it is made of, then the values of the body and the lab.
struct BiologyView: View {
    @Environment(AppModel.self) private var app
    /// Kept as it was when "Share" was tapped, so the picture that is sent is the one on the screen.
    @State private var picture: BioAgePicture?

    var body: some View {
        // Calculated once per redraw and handed down; the groups open and close in their own view.
        let labs = app.store.labHistory
        let result = app.health.bioAge.result(on: app.day)
        HeraPage(spacing: Space.section, topOnMac: Space.medium) {
            top(result, labs)
            BodyValues()
            LabSummary(labs: labs, rejected: result?.rejected ?? [])
            footer
        }
        .respectsReduceMotion()
        .navigationTitle(tr("Biology", "Biologie"))
        .toolbar {
            // On the Mac it stands in the bar of the window.
            #if os(iOS)
            WorkSignItem(isShown: app.workSignal.isShown)
            #endif
            ToolbarItem(placement: .primaryAction) { menu(result).toolbarMenu() }
        }
        .sheet(item: $picture) { picture in ShareBioAgeSheet(picture: picture) }
        .task(id: result?.id) { if AppModel.opensBioAgePicture { picture = result.flatMap(BioAgePicture.init) } }
    }

    // MARK: Biological Age

    @ViewBuilder private func top(_ result: BioAgeResult?, _ labs: LabHistory) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if app.health.phase == .starting {
                BioPlaceholder()
            } else if let result {
                // Not with a very high blood pressure: that is read first, and alone.
                if asksQuestions, !result.isUrgent { QuestionnaireInvitation() }
                age(result)
            } else {
                noResult
            }
        }
        if let result, result.hasNumber, !result.isUrgent {
            BioContributors(result: result, labs: labs)
        }
    }

    @ViewBuilder private func age(_ result: BioAgeResult) -> some View {
        if result.isUrgent {
            UrgentPressureCard()
        } else if result.hasNumber {
            BioAgeTabCard(result: result, weeks: app.health.bioAge.weeks(until: result),
                          changeText: app.health.bioAge.previous(to: result).flatMap { result.changeText(since: $0) })
                .animation(.snappy, value: app.health.version)
        } else {
            BioMissingCard(result: result)
        }
        // One figure of Hera per page, and the number comes before her. While the invitation is there, she stands in it.
        if !result.isUrgent, !asksQuestions { BuddyNote(screen: .biology) }
        if !dueQuestions.isEmpty, !app.health.isMirror { stillTrue }
    }

    // MARK: Questions

    private var asksQuestions: Bool { !app.store.person.answers.hasOwnAnswers && !app.health.isMirror }

    private var dueQuestions: [BioQuestionID] { BioQuestionnaire.standard.due(app.store.person.answers, on: DayKey(Date())) }

    /// Half a year later: a short look instead of the whole questionnaire.
    private var stillTrue: some View {
        Button { app.open(.questionnaire) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "checklist")
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Still true?", "Stimmt das noch?")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(tr("Some answers are more than half a year old.", "Ein paar Antworten sind älter als ein halbes Jahr.")).font(.footnote).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(Space.medium)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    // MARK: No result at all

    @ViewBuilder private var noResult: some View {
        if app.health.isCalculating || app.health.isFirstLook {
            BioPlaceholder()
        } else if !app.isToday, !app.health.bioAge.isEmpty {
            HeraCard {
                EmptyHint(symbol: "calendar",
                          title: tr("No number for this week yet", "Für diese Woche gibt es noch keine Zahl"),
                          message: tr("Your first Biological Age came later.", "Dein erstes biologisches Alter kam später."),
                          actionTitle: tr("Show today", "Heute zeigen"),
                          action: { app.day = DayKey(Date()) }, hera: .uncertain)
            }
        } else if app.health.isMirror {
            HeraCard {
                EmptyHint(symbol: "iphone.radiowaves.left.and.right",
                          title: tr("Nothing from your iPhone yet", "Noch nichts von deinem iPhone"),
                          message: tr("Open Hera on your iPhone in the same Wi-Fi. Your results then come here by themselves.",
                                      "Öffne Hera auf deinem iPhone im selben WLAN. Deine Ergebnisse kommen dann von selbst hierher."),
                          actionTitle: tr("Open settings", "Einstellungen öffnen"),
                          action: { app.open(.settings) }, hera: .uncertain)
            }
        } else {
            if asksQuestions { QuestionnaireInvitation() }
            if !app.health.hasBeenAsked { allowHealth } else if !asksQuestions { waiting }
        }
    }

    private var waiting: some View {
        HeraCard {
            EmptyHint(symbol: "hourglass",
                      title: tr("No data yet", "Noch keine Daten"),
                      message: tr("Wear a watch or a ring for two weeks, or enter your nights yourself. Your first number then comes by itself.",
                                  "Trag zwei Wochen lang Uhr oder Ring, oder trag deine Nächte selbst ein. Deine erste Zahl kommt dann von selbst."),
                      hera: .uncertain)
        }
    }

    private var allowHealth: some View {
        HeraCard {
            EmptyHint(symbol: "heart.text.square",
                      title: tr("Apple Health isn't connected yet", "Apple Health ist noch nicht verbunden"),
                      message: tr("Sleep, steps and pulse make up a large part of your Biological Age. You can enter measurements and lab values without it.",
                                  "Schlaf, Schritte und Puls machen einen großen Teil deines biologischen Alters aus. Messungen und Laborwerte kannst du auch ohne eintragen."),
                      actionTitle: tr("Allow Apple Health", "Apple Health erlauben"),
                      action: { app.open(.welcome) }, hera: asksQuestions ? nil : .uncertain)
        }
    }

    // MARK: Bottom and menu

    private var footer: some View {
        Text(BioAgeResult.whatItIs)
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    private func menu(_ result: BioAgeResult?) -> some View {
        Menu {
            if !app.health.isMirror {
                Button(tr("Add measurement", "Messung eintragen"), systemImage: "ruler") { app.open(.newMeasurement(nil)) }
                Button(tr("Read a lab report", "Befund einlesen"), systemImage: "doc.text.viewfinder") { app.open(.labScan) }
                Button(tr("My answers", "Meine Antworten"), systemImage: "checklist") { app.open(.questionnaire) }
                Divider()
            }
            if let new = result.flatMap(BioAgePicture.init) {
                Button(tr("Share", "Teilen"), systemImage: "square.and.arrow.up") { picture = new }
            }
            Button(tr("What the numbers mean", "Was die Zahlen bedeuten"), systemImage: "questionmark.circle") { app.open(.guide) }
        } label: {
            Label(tr("More", "Mehr"), systemImage: "ellipsis")
        }
    }
}

extension BioAgeResult {
    /// Said on the Biology page and in the questionnaire, in the same words.
    static var whatItIs: String {
        tr("Biological Age is an estimate from large studies, not a medical result.",
           "Das biologische Alter ist eine Schätzung aus großen Studien, kein medizinischer Befund.")
    }

    /// A very high blood pressure comes first; years would only distract from it.
    var isUrgent: Bool { notes.contains(.veryHighBloodPressure) }
}

extension [BioAgeResult] {
    /// Weeks with a number so far. The pace needs twelve of them.
    func weeks(until result: BioAgeResult) -> Int { count { $0.hasNumber && $0.week <= result.week } }
}

extension HealthCenter {
    /// Changes with every calculation and with the week on the page, for work that is done once per result.
    func key(_ result: BioAgeResult) -> String { "\(version) \(result.id)" }
}

/// Calm grey shapes in the place of the ring and its words, while the results are read or calculated for the first time.
struct BioPlaceholder: View {
    var body: some View {
        HeraCard {
            HStack(spacing: Space.large) {
                Circle().strokeBorder(Palette.raised, lineWidth: 12).frame(width: 148, height: 148)
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach([120, 80, 64], id: \.self) { width in
                        RoundedRectangle(cornerRadius: 6).fill(Palette.raised).frame(maxWidth: CGFloat(width)).frame(height: width == 120 ? 20 : 14)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Space.medium)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Loading", "Wird geladen"))
    }
}
