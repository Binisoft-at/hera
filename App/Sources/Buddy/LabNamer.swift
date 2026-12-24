import FoundationModels
import SwiftUI
import BinisoftKit
import HeraCore

// Which test an unknown name on a lab report means. The model on the device goes first, Claude gets the rest if the person agreed.
// Both only choose from Hera's list, and `LabResult.assigned` checks every choice. Never sent: a value, a day, the laboratory.

extension BuddyCenter {
    private var namers: [BrainKind] { BrainLadder.steps(for: .nameTests, settings: settings, availability: availability) }
    var canNameTests: Bool { !namers.isEmpty }
    /// Whether a name on a report can leave this device, for the sentence on the pages of the import.
    var asksClaudeForNames: Bool { namers.contains(.cloud) }
    /// Changes when another model can help, so that names are asked again.
    var namerKey: String { namers.map { $0 == .cloud ? "cloud" : "device" }.joined(separator: "+") }

    /// `found` gets each match as soon as it is there. It has to check it, and says whether it was taken.
    /// - Returns: false when a model couldn't be asked, so that the names left over are worth another try.
    @discardableResult
    func nameTests(_ results: [LabResult], library: LabLibrary, found: (_ markerId: String, _ results: [UUID]) -> Bool) async -> Bool {
        var open = LabNaming.questions(results), hasAnswer = true
        for brain in namers where !open.isEmpty && !Task.isCancelled {
            var matches: [Int: String] = [:]
            switch brain {
            case .onDevice: matches = await namesOnDevice(open, results, library)
            case .cloud:
                let answer = await namesFromClaude(open, library)
                (matches, hasAnswer) = (answer ?? [:], answer != nil)
            case .templates: break
            }
            guard !Task.isCancelled else { return false }
            open.removeAll { question in matches[question.id].map { found($0, question.results) } ?? false }
        }
        return hasAnswer && !Task.isCancelled
    }

    /// One name after the other. The small model can't hold the whole list, so it chooses from the few tests that fit.
    private func namesOnDevice(_ questions: [LabNameQuestion], _ results: [LabResult], _ library: LabLibrary) async -> [Int: String] {
        var matches: [Int: String] = [:]
        for question in questions {
            guard !Task.isCancelled, let result = results.first(where: { question.results.contains($0.id) }) else { break }
            let candidates = await Task.detached(priority: .userInitiated) { LabNaming.candidates(for: result, library) }.value
            guard !candidates.isEmpty else { continue }
            if let match = await OnDeviceBrain.match(question, candidates: candidates) { matches[question.id] = match }
        }
        return matches
    }

    /// nil when there was no answer. An empty one says that Claude knows none of them.
    private func namesFromClaude(_ questions: [LabNameQuestion], _ library: LabLibrary) async -> [Int: String]? {
        guard let key = SecretStore.text(.claude), !settings.cloudModelID.isEmpty else { return nil }
        do {
            let turn = try await send(.labNames(questions, library: library, model: model(settings.cloudModelID)), key: key)
            switch turn.stop {
            case .finished: return LabNaming.read(turn.text)
            case .schemaFailed: return nil
            // The same names would end the same way, and every try costs money.
            default: return [:]
            }
        } catch {
            AppLog.notice("Claude didn't match the names: \(ClaudeClient.failure(error))", category: "labs")
            return nil
        }
    }
}

extension OnDeviceBrain {
    /// The marker this name means, or nil. Asked twice with the list turned round: a small model that guesses takes what stands first.
    static func match(_ question: LabNameQuestion, candidates: [Biomarker]) async -> String? {
        guard let first = await choice(question, candidates), let second = await choice(question, candidates.reversed()), first == second else { return nil }
        return first
    }

    private static func choice(_ question: LabNameQuestion, _ candidates: [Biomarker]) async -> String? {
        let names = Dictionary(candidates.map { (LabNaming.choice($0), $0.id) }) { first, _ in first }
        do {
            let entries = DynamicGenerationSchema(name: "Entry", description: "An entry of the list, or none", anyOf: candidates.map(LabNaming.choice) + [LabNaming.none])
            let answer = DynamicGenerationSchema(name: "Match", properties: [.init(name: "entry", description: "The same test as the printed one", schema: entries)])
            let session = LanguageModelSession(instructions: LabNaming.instructions)
            let prompt = "The printed test:\n\(question.text)\n\nThe list:\n" + candidates.map { "- " + LabNaming.choice($0) }.joined(separator: "\n") + "\n- none"
            let response = try await session.respond(to: prompt, schema: GenerationSchema(root: answer, dependencies: []), includeSchemaInPrompt: true, options: GenerationOptions(sampling: .greedy))
            let entry = try response.content.value(String.self, forProperty: "entry")
            return names[entry]
        } catch {
            AppLog.notice("On-device model didn't match a name: \(type(of: error))", category: "labs")
            return nil
        }
    }
}

// MARK: - Stored reports

extension AppModel {
    private static let versionKey = "labs.libraryVersion", askedKey = "labs.askedNames"
    /// A Mac only shows what the iPhone holds, and the demo has nothing unknown.
    private var canChangeLabs: Bool { !isSandbox && !launch.isDemo && !health.isMirror }

    /// After an update Hera knows more tests. What she kept as printed until now gets its marker.
    func lookAgainAtLabs() {
        guard canChangeLabs, UserDefaults.standard.integer(forKey: Self.versionKey) < LabLibrary.version else { return }
        UserDefaults.standard.set(LabLibrary.version, forKey: Self.versionKey)
        let reports = store.labReports
        saveNamed(LabSecondLook.changes(in: reports, library: store.labLibrary), before: reports, names: [:])
    }

    /// Asks a model about the stored tests that still have no marker. Each name once, and once more when another model can help.
    func nameStoredTests() {
        guard canChangeLabs, buddy.canNameTests, namingTask == nil else { return }
        // Not tied to a page: an answer that is on its way isn't lost when the page closes.
        namingTask = Task {
            await askForStoredTests()
            namingTask = nil
        }
    }

    private func askForStoredTests() async {
        let library = store.labLibrary, key = buddy.namerKey, before = store.labReports
        var asked = Set(UserDefaults.standard.stringArray(forKey: Self.askedKey) ?? [])
        func mark(_ result: LabResult) -> String { [String(LabLibrary.version), key, result.printedName, result.unit ?? "", result.section ?? ""].joined(separator: "|") }
        let open = before.flatMap(\.results).filter { $0.markerId == nil && !asked.contains(mark($0)) }
        guard !open.isEmpty else { return }
        var new = before, names: [String: String] = [:]
        let hasAnswer = await buddy.nameTests(open, library: library) { marker, results in
            var isTaken = false
            for report in new.indices {
                for index in new[report].results.indices where results.contains(new[report].results[index].id) {
                    guard let named = new[report].results[index].assigned(to: marker, library), !new[report].results.contains(where: { $0.markerId == named.markerId }) else { continue }
                    new[report].results[index] = named
                    if let name = named.nameToLearn(library) { names[name] = marker }
                    isTaken = true
                }
            }
            return isTaken
        }
        if hasAnswer {
            asked.formUnion(open.map { mark($0) })
            UserDefaults.standard.set(asked.sorted(), forKey: Self.askedKey)
        }
        // Only reports nobody changed in the meantime.
        let now = Dictionary(store.labReports.map { ($0.id, $0) }) { first, _ in first }
        let changed = zip(before, new).filter { $0 != $1 && now[$0.id] == $0 }.map { $0.1 }
        saveNamed(changed, before: before, names: names)
    }

    private func saveNamed(_ changed: [LabReport], before: [LabReport], names: [String: String]) {
        guard !changed.isEmpty else { return }
        let old = Dictionary(before.map { ($0.id, $0) }) { first, _ in first }
        let count = changed.reduce(0) { sum, report in sum + zip(report.results, old[report.id]?.results ?? []).filter { $0.markerId != $1.markerId || $0.canonical != $1.canonical }.count }
        store.saveReports(changed, names: names, message: count == 1 ? tr("I recognised 1 more lab test", "Ich habe 1 weiteren Labortest erkannt")
            : tr("I recognised \(count) more lab tests", "Ich habe \(count) weitere Labortests erkannt"))
    }
}
