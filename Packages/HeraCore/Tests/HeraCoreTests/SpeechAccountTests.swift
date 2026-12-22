import Foundation
import Testing
@testable import HeraCore
@testable import HeraPrograms

@Suite("The ElevenLabs account")
struct SpeechAccountTests {
    private let list = Data(#"""
    {"voices":[{"voice_id":"m1","name":"Paul","labels":{"gender":"male","accent":"austrian","description":"warm"},"preview_url":"https://example.com/a.mp3"},
    {"voice_id":"f1","name":"anna","labels":{"gender":"Female","descriptive":"soft_calm"},"preview_url":"file:///etc/x"},
    {"voice_id":"","name":"no id"},{"name":"none"},{"voice_id":"x1","name":"My voice","labels":{}, "preview_url":null}]}
    """#.utf8)

    @Test("Voices with gender, words and sample")
    func voices() throws {
        let voices = try #require(SpeechAccount.voices(list))
        #expect(voices.map(\.id) == ["f1", "x1", "m1"])
        #expect(voices.map(\.gender) == [.female, .other, .male])
        #expect(voices.map(\.detail) == ["Soft calm", "", "Austrian, warm"])
        #expect(voices.map { $0.sample?.absoluteString } == [nil, nil, "https://example.com/a.mp3"])
        #expect(SpeechAccount.voices(Data("<html>".utf8)) == nil)
        #expect(SpeechAccount.voices(Data("{}".utf8)) == nil)
    }

    @Test("Characters of the month")
    func allowance() throws {
        let allowance = try #require(SpeechAccount.allowance(Data(#"{"tier":"creator","character_count":25000,"character_limit":100000,"next_character_count_reset_unix":1800000000}"#.utf8)))
        #expect(allowance.left == 75_000 && allowance.share == 0.25)
        #expect(allowance.renews == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(SpeechAccount.allowance(Data(#"{"character_count":1e300,"character_limit":1}"#.utf8)) == nil)
        #expect(SpeechAccount.allowance(Data(#"{"character_count":120,"character_limit":100}"#.utf8))?.left == 0)
        #expect(SpeechAccount.Allowance(used: 0, limit: 0).share == 0)
    }

    @Test("The first voice of each kind is chosen, and a chosen one stays")
    func completed() throws {
        let account = SpeechAccount(voices: try #require(SpeechAccount.voices(list)))
        let fresh = account.completed(SpeechVoices(female: "", male: ""))
        #expect(fresh.female == "f1" && fresh.male == "m1")
        #expect(account.completed(SpeechVoices(female: "x1", male: "gone")).female == "x1")
        #expect(account.completed(SpeechVoices(female: "x1", male: "gone")).male == "m1")
        #expect(SpeechAccount(voices: []).completed(SpeechVoices(female: "a", male: "b")).female == "a")
        let own = SpeechAccount(voices: [.init(id: "x1", name: "Me", gender: .other, detail: "")])
        #expect(own.completed(SpeechVoices(female: "", male: "")).female == "x1")
    }

    @Test("Problems in plain words")
    func problems() {
        #expect(SpeechProblem.from(status: 200, body: Data()) == nil)
        #expect(SpeechProblem.from(status: 401, body: Data()) == .wrongKey)
        #expect(SpeechProblem.from(status: 401, body: Data(#"{"detail":{"status":"missing_permissions"}}"#.utf8)) == .missingPermission)
        #expect(SpeechProblem.from(status: 401, body: Data(#"{"detail":{"status":"quota_exceeded"}}"#.utf8)) == .usedUp)
        #expect(SpeechProblem.from(status: 402, body: Data()) == .voiceNotAllowed)
        #expect(SpeechProblem.from(status: 400, body: Data("voice_not_found".utf8)) == .voiceMissing)
        #expect(SpeechProblem.from(status: 503, body: Data()) == .busy)
        #expect(SpeechProblem.from(URLError(.timedOut)) == .timedOut)
        #expect(SpeechProblem.from(URLError(.notConnectedToInternet)) == .offline)
        #expect(SpeechProblem.from(CocoaError(.fileWriteOutOfSpace)) == .noSpace)
        let all: [SpeechProblem] = [.noKey, .wrongKey, .missingPermission, .usedUp, .voiceNotAllowed, .voiceMissing, .busy, .offline, .timedOut, .noAudio, .noSpace, .other(418)]
        for problem in all {
            for isGerman in [true, false] {
                let text = HeraLanguage.$forced.withValue(isGerman) { problem.text }
                #expect(text.hasSuffix(".") && !text.contains("—") && !text.contains("–") || text.hasSuffix("?") || text.hasSuffix("”.") || text.hasSuffix("ein."))
            }
            #expect(problem.stopsEverything != (problem.retryDelay(attempt: 0) != nil) || problem == .other(418))
            #expect(problem.retryDelay(attempt: 3) == nil)
        }
    }

    @Test("Only long guides ask before they are bought")
    func cost() {
        func request(_ count: Int) -> SpeechRequest {
            SpeechRequest(clip: SpeechClip(text: String(repeating: "a", count: count), style: .calm, previous: "", next: "", seconds: 1), voiceID: "v", model: .flash, language: .german)
        }
        #expect(!SpeechCost([request(300), request(500)]).needsQuestion)
        let long = SpeechCost([request(1_000), request(1_400)])
        #expect(long.needsQuestion && long.files == 2)
        #expect(HeraLanguage.$forced.withValue(true) { long.text }.contains("etwa 3 min Sprache"))
        #expect(long.fits(nil) && !long.fits(.init(used: 9_000, limit: 10_000)) && long.fits(.init(used: 0, limit: 10_000)))
    }
}
