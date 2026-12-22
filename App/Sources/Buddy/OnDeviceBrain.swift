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
    }

    /// The checked answer, or nil when Hera's own text is the better one. `onText` gets only sentences that passed the check.
    func answer(_ question: String, context: BuddyContext, onText: (String) -> Void) async -> String? {
        for attempt in 0...1 {
            let isFirst = usedTokens == 0 || session == nil
            var prompt = HeraPrompts.onDevicePrompt(question: question, context: context, includesFacts: true)
            if let retry { prompt += "\n\n" + retry }
            if !isFirst, budget.mustRestart(usedTokens: usedTokens + budget.estimatedTokens(prompt)) { forget() }
            let session = session(for: context)
            let check = AnswerCheck(facts: context.facts, question: question, today: context.day, isGerman: context.isGerman)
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
            usedTokens += budget.estimatedTokens(prompt) + budget.estimatedTokens(seen)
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
        usedTokens = budget.estimatedTokens(wanted)
        let new = LanguageModelSession(instructions: wanted)
        session = new
        return new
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
