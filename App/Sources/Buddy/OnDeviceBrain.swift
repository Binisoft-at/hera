import Foundation
import FoundationModels
import BinisoftKit
import HeraCore

/// Apple's model on the device: free, private, works without internet. Hera hands it the facts and checks what it says.
@MainActor
final class OnDeviceBrain {
    private var session: LanguageModelSession?
    /// Another day, tone or language starts a new session.
    private var instructions = ""
    private var usedTokens = 0
    /// The session has already been asked something.
    private var hasTalked = false
    /// The chat and the day the session belongs to. In another one, what was said before doesn't count.
    private var talk: (chat: UUID, day: DayKey)?
    private let budget = ContextBudget()

    static var state: OnDeviceState {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale(identifier: HeraLanguage.isGerman ? "de" : "en")) ? .available : .languageNotSupported
        case .unavailable(.deviceNotEligible): return .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
        case .unavailable(.modelNotReady): return .notReady
        case .unavailable: return .unavailable
        }
    }

    /// Loads the model before the person has finished typing.
    func prepare(_ context: BuddyContext) {
        guard Self.state == .available else { return }
        session(for: context).prewarm()
    }

    func forget() {
        session = nil
        usedTokens = 0
        hasTalked = false
    }

    /// The checked answer, or nil when Hera's own text is the better one. `onText` gets only sentences that passed the check.
    /// - Parameter earlier: the last questions of the chat, for the first prompt of a session.
    func answer(_ question: String, context: BuddyContext, chat: UUID, earlier: [EarlierQuestion], onText: (String) -> Void) async -> String? {
        if let talk, talk.chat != chat || talk.day != context.today { forget() }
        talk = (chat, context.today)
        for attempt in 0...1 {
            func asking() -> String {
                HeraPrompts.onDevicePrompt(question: question, context: context, earlier: hasTalked ? [] : earlier) + (retry.map { "\n\n" + $0 } ?? "")
            }
            var session = self.session(for: context)
            if hasTalked, budget.mustRestart(usedTokens: usedTokens + estimatedTokens(asking())) {
                forget()
                session = self.session(for: context)
            }
            let prompt = asking()
            hasTalked = true
            let check = AnswerCheck(facts: context.facts, question: question, today: context.today, isGerman: context.isGerman)
            var gate = SentenceGate(check: check), seen = "", shown = ""
            do {
                let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: 500)
                for try await part in session.streamResponse(to: prompt, options: options) {
                    // The stream repeats everything so far.
                    guard part.content.hasPrefix(seen) else { continue }
                    let new = String(part.content.dropFirst(seen.count))
                    seen = part.content
                    let passed = gate.feed(new)
                    guard !passed.isEmpty else { continue }
                    shown += passed
                    onText(shown)
                }
            } catch is CancellationError {
                forget()
                return nil
            } catch let error as LanguageModelSession.GenerationError {
                AppLog.notice("On-device model stopped: \(Self.name(error))", category: "buddy")
                forget()
                if case .exceededContextWindowSize = error, attempt == 0 { continue }
                return nil
            } catch {
                AppLog.notice("On-device model stopped: \(type(of: error))", category: "buddy")
                forget()
                return nil
            }
            usedTokens += estimatedTokens(prompt) + estimatedTokens(seen)
            switch check.verdict(for: seen, attempt: attempt) {
            case .show:
                retry = nil
                return seen.trimmingCharacters(in: .whitespacesAndNewlines)
            case .retry(let instruction):
                retry = instruction
                onText("")
            case .useTemplate:
                retry = nil
                forget()
                return nil
            }
        }
        retry = nil
        return nil
    }

    private var retry: String?

    private func session(for context: BuddyContext) -> LanguageModelSession {
        let wanted = HeraPrompts.onDeviceInstructions(context)
        if let session, wanted == instructions { return session }
        instructions = wanted
        usedTokens = estimatedTokens(wanted)
        hasTalked = false
        let new = LanguageModelSession(instructions: wanted)
        session = new
        return new
    }

    /// A name for a chat, made in a session of its own. nil when there is none that can be used.
    static func title(question: String, answer: String, isGerman: Bool) async -> String? {
        guard state == .available else { return nil }
        do {
            let session = LanguageModelSession(instructions: ChatTitles.instructions(isGerman: isGerman))
            let response = try await session.respond(to: ChatTitles.prompt(question: question, answer: answer), options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 24))
            return ChatTitles.accepted(response.content, question: question, isGerman: isGerman)
        } catch {
            AppLog.notice("On-device model made no title: \(type(of: error))", category: "buddy")
            return nil
        }
    }

    private static func name(_ error: LanguageModelSession.GenerationError) -> String {
        switch error {
        case .exceededContextWindowSize: "too long"
        case .guardrailViolation: "safety rules"
        case .unsupportedLanguageOrLocale: "language"
        case .rateLimited: "too many requests"
        case .assetsUnavailable: "model not loaded"
        default: "other"
        }
    }
}
