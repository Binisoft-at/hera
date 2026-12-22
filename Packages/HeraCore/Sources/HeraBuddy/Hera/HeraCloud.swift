import Foundation
import HeraBase

/// Hera's side of the cloud model: which facts go out, and what the owner reads before saying yes.
/// The request and the "What is sent" sheet use the same function, so they can't differ.
public enum HeraCloud {
    public static let provider = "Anthropic"

    /// Off, with the recommended model filled in.
    public static let standardSettings = BrainSettings(cloudProvider: provider, cloudModelID: ClaudeModel.standard.id)

    /// Exactly the facts a question takes along.
    public static func facts(_ context: BuddyContext, hidesHealthData: Bool) -> [BuddyFact] {
        let all = HeraPrompts.facts(for: context)
        return context.speak { FactSheet.fitting(hidesHealthData ? all.withoutHealthData : all) }
    }

    /// For the "What is sent" sheet, before or after sending. In the context's language.
    /// What tools read later isn't in here; `SentLog` holds every word that went out.
    /// - Parameter continuesChat: the question goes into a conversation, so what was said there goes along again.
    public static func report(question: String, context: BuddyContext, settings: BrainSettings, names: [String] = [], continuesChat: Bool = false) -> SentReport {
        let hides = settings.hidesHealthDataFromCloud
        let sent = facts(context, hidesHealthData: hides)
        return context.speak {
            SentReport(question: question, facts: sent, heldBack: hides ? context.facts.filter(\.isHealthData).count : 0,
                       names: names, mayAskForMore: !hides, continuesChat: continuesChat)
        }
    }

    /// - Parameter names: the owner's names, which are taken out of everything that is sent.
    public static func conversation(model: ClaudeModel, persona: BuddyPersona, tools: [ToolSpec], names: [String] = []) -> ClaudeConversation {
        ClaudeConversation(model: model, system: HeraPrompts.cloudSystem(persona, hasTools: !tools.isEmpty), tools: tools, hiddenNames: names)
    }

    /// The conversation the next question goes into. A long one, or one with another model, tone or other tools, starts afresh
    /// with the last exchanges as plain text. While health values are held back those stay here too, because
    /// earlier answers are full of them.
    public static func conversation(continuing old: ClaudeConversation?, chat: BuddyChat, model: ClaudeModel, persona: BuddyPersona, tools: [ToolSpec],
                                    settings: BrainSettings, names: [String] = []) -> ClaudeConversation {
        let fresh = conversation(model: model, persona: persona, tools: tools, names: names)
        guard let old else { return fresh }
        let isSame = old.model.id == fresh.model.id && old.system == fresh.system && old.tools == fresh.tools
        guard !isSame || old.shouldRestart else { return old }
        return fresh.restarted(with: settings.hidesHealthDataFromCloud ? [] : chat.recentExchanges(maxTokens: 2_000))
    }

    /// Adds a question with everything new since the last one.
    public static func ask(_ question: String, in conversation: inout ClaudeConversation, context: BuddyContext, settings: BrainSettings) {
        let sent = facts(context, hidesHealthData: settings.hidesHealthDataFromCloud)
        context.speak { conversation.ask(question, facts: sent) }
    }

    /// Checks an answer of the cloud model against everything it was told in this conversation.
    public static func check(question: String, conversation: ClaudeConversation, context: BuddyContext, settings: BrainSettings) -> AnswerCheck {
        // In conversations about a plan more room is needed than for an explanation.
        var check = AnswerCheck(facts: facts(context, hidesHealthData: settings.hidesHealthDataFromCloud), question: question, toolResults: [conversation.knownText],
                                today: context.today, isGerman: LanguageGuard.isGerman(question) ?? context.isGerman, limits: TextLimits(characters: 1_600, sentences: 16))
        check.mayClaimSaved = conversation.hasConfirmedChange
        return check
    }

    // MARK: Consent

    public static func consentTitle() -> String { tr("Let Claude answer?", "Soll Claude antworten?") }

    /// The paragraphs above the two buttons. Raise `CloudConsent.currentVersion` when their meaning changes.
    /// `allowsFallback` as in `ClaudeConversation.request`.
    public static func consentText(model: ClaudeModel, hidesHealthData: Bool, allowsFallback: Bool = true) -> [String] {
        let fallback = allowsFallback && model.hasFallback
            ? tr("If a safety check stops this model at a harmless question, another Claude model from Anthropic may answer.",
                 "Wenn eine Sicherheitsprüfung dieses Modell bei einer harmlosen Frage stoppt, darf ein anderes Claude-Modell von Anthropic antworten.") : nil
        return [hidesHealthData
            ? tr("Hera will send your question to Anthropic, a company in the USA. Health values stay on this device. What you type yourself is sent as you write it.",
                 "Hera schickt deine Frage an Anthropic, eine Firma in den USA. Gesundheitswerte bleiben auf diesem Gerät. Was du selbst schreibst, wird so gesendet.")
            : tr("Hera will send your question and the facts it needs to Anthropic, a company in the USA. That can include scores, heart rate, sleep, workouts, journal entries and lab values.",
                 "Hera schickt deine Frage und die nötigen Fakten an Anthropic, eine Firma in den USA. Das können Werte, Puls, Schlaf, Trainings, Einträge im Journal und Laborwerte sein."),
         hidesHealthData ? nil
            : tr("When you import a lab report, Claude also gets the names of tests Hera doesn't know, with unit, range and the heading above them, such as Urine. It doesn't get the results for this.",
                 "Wenn du einen Befund einliest, bekommt Claude auch die Namen von Tests, die Hera nicht kennt, mit Einheit, Bereich und der Überschrift darüber, zum Beispiel Urin. Die Ergebnisse bekommt es dafür nicht."),
         tr("Hera never adds your name, birth date or location.", "Namen, Geburtsdatum und Standort fügt Hera nie hinzu."),
         [model.retentionText, fallback].compactMap { $0 }.joined(separator: " "),
         tr("You pay Anthropic directly for each answer. You can turn this off at any time. Without Claude, Hera answers on this device.",
            "Du bezahlst jede Antwort direkt bei Anthropic. Du kannst das jederzeit ausschalten. Ohne Claude antwortet Hera auf diesem Gerät.")].compactMap { $0 }
    }

    public static func consent(for settings: BrainSettings, on day: DayKey) -> CloudConsent {
        CloudConsent(day: day, provider: settings.cloudProvider, modelID: settings.cloudModelID, includesHealthData: !settings.hidesHealthDataFromCloud)
    }
}
