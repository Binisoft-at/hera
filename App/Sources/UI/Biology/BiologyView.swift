import SwiftUI
import HeraCore

/// The Biology tab: the Biological Age, how sure it is, what it is made of, and the values of the body and the lab.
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
                age(result, labs)
            } else {
                noResult
            }
        }
        if let result, result.hasNumber, !result.isUrgent {
            BioContributors(result: result, labs: labs)
            PaceCard(result: result, weeks: app.health.bioAge.count { $0.hasNumber && $0.week <= result.week })
        }
    }

    @ViewBuilder private func age(_ result: BioAgeResult, _ labs: LabHistory) -> some View {
        if result.isUrgent {
            UrgentPressureCard()
        } else if result.hasNumber {
            hero(result)
            ConfidenceCard(result: result, labs: labs)
            // One figure of Hera per page, and the number comes before her. While the invitation is there, she stands in it.
            if !asksQuestions { BuddyNote(screen: .biology) }
        } else {
            BioMissingCard(result: result, showsHera: !asksQuestions)
            if !result.items.isEmpty { ConfidenceCard(result: result, labs: labs) }
        }
        if !dueQuestions.isEmpty, !app.health.isMirror { stillTrue }
    }

    private func hero(_ result: BioAgeResult) -> some View {
        let before = app.health.bioAge.previous(to: result)
        return HeraCard {
            VStack(spacing: Space.large) {
                stand(result)
                Button { app.open(.metric(.biologicalAge)) } label: {
                    BioAgeHeadline(result: result, change: before.flatMap { result.change(since: $0) }, changeText: before.flatMap { result.changeText(since: $0) })
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Shows history and reasons", "Zeigt Verlauf und Gründe"))
                VStack(spacing: Space.small) {
                    Hairline()
                    more
                }
                // The row is as high as a finger, so it brings its own air below.
                .padding(.bottom, -Space.small)
            }
        }
        .animation(.snappy, value: app.health.version)
    }

    /// "As of 21 December", and the next Monday on the other side.
    private func stand(_ result: BioAgeResult) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                computed(result)
                Spacer(minLength: Space.small)
                following
            }
            // Large text: one below the other instead of two narrow columns.
            VStack(alignment: .leading, spacing: 2) {
                computed(result)
                following
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func computed(_ result: BioAgeResult) -> some View {
        Text(tr("As of \(HeraFormat.day(result.computedOn))", "Stand \(HeraFormat.day(result.computedOn))"))
    }

    @ViewBuilder private var following: some View {
        if app.isToday {
            Text(BioWeek.nextUpdateText(from: BioWeek.day(at: Date())))
        } else {
            Button(tr("Show today", "Heute zeigen")) { withAnimation(.snappy) { app.day = DayKey(Date()) } }
                .buttonStyle(.plain).foregroundStyle(Palette.accent)
        }
    }

    private var more: some View {
        Button { app.open(.metric(.biologicalAge)) } label: {
            HStack {
                Text(tr("History, reasons and what helps", "Verlauf, Gründe und was hilft")).font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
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
        if app.health.isCalculating {
            HeraCard { CalculatingNote(progress: app.health.progress) }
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
                      message: tr("Wear your watch for two weeks, day and night. Your first number comes by itself.",
                                  "Trag deine Uhr zwei Wochen lang, Tag und Nacht. Deine erste Zahl kommt dann von selbst."),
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

extension HealthCenter {
    /// Changes with every calculation and with the week on the page, for work that is done once per result.
    func key(_ result: BioAgeResult) -> String { "\(version) \(result.id)" }
}

/// Calm grey shapes while the stored results are read.
struct BioPlaceholder: View {
    var body: some View {
        HeraCard {
            VStack(spacing: Space.medium) {
                Circle().fill(Palette.raised).frame(width: 150, height: 150)
                RoundedRectangle(cornerRadius: 6).fill(Palette.raised).frame(width: 220, height: 20)
                RoundedRectangle(cornerRadius: 6).fill(Palette.raised).frame(width: 160, height: 14)
            }
            .frame(maxWidth: .infinity, minHeight: 280)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Loading", "Wird geladen"))
    }
}

/// While the whole history is calculated: Hera thinks, and a bar when the end is known.
struct CalculatingNote: View {
    let progress: Double?

    var body: some View {
        VStack(spacing: Space.medium) {
            BuddyFigure(mood: .thinking, size: 64)
            Text(tr("Hera is calculating", "Hera rechnet")).font(.headline).foregroundStyle(Palette.text)
            if let progress {
                ProgressView(value: min(max(progress, 0), 1)).tint(Palette.info).frame(maxWidth: 220)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.large)
    }
}
