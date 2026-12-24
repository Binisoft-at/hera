import Foundation
import HeraBase
@testable import HeraBuddy
import Testing

@Suite struct ClaudeStreamTests {
    // Spec 08, 11.6, example 22.
    @Test func helloStream() throws {
        var parser = ClaudeStreamParser()
        let events = try parser.feed(data: Sample.fixture("hello"))
        #expect(events == [.started(modelID: "model-a"), .text("Hello"), .text("!"), .finished])
        let turn = try parser.turn()
        #expect(turn.text == "Hello!" && turn.stop == .finished && turn.next == .show("Hello!") && turn.modelID == "model-a")
        #expect(turn.usage == ClaudeUsage(input: 25, output: 15))
    }

    @Test func toolStream() throws {
        let turn = try Sample.turn(Sample.fixture("tool"))
        #expect(turn.toolCalls == [ToolCall(id: "toolu_1", name: "get_metric", input: ["metric": "hrv", "days": 7]), ToolCall(id: "toolu_2", name: "get_scores", input: ["day": "2026-12-21"])])
        #expect(turn.next == .runTools(turn.toolCalls))
        #expect(turn.text == "Ich schaue mir die letzten Nächte an.")
        #expect(turn.usage == ClaudeUsage(input: 900, output: 120, cacheWrite: 3_500))
        // Thinking comes back with its signature, even when its text is empty.
        #expect(turn.content.first == ["type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJl"])
        #expect(turn.content.count == 4 && turn.echo == turn.content)
    }

    /// Wherever the network cuts the bytes, also inside "ä", the answer is the same.
    @Test func anySplitGivesTheSameTurn() throws {
        let data = try Sample.fixture("tool")
        let whole = try Sample.turn(data)
        for size in [1, 2, 3, 5, 7, 16, 61, 255, 1_024] {
            var parser = ClaudeStreamParser(), rest = data[...]
            while !rest.isEmpty { _ = try parser.feed(data: Data(rest.prefix(size))); rest = rest.dropFirst(size) }
            #expect(try parser.turn() == whole)
        }
        for ending in ["\r\n", "\r"] {
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: ending)
            var parser = ClaudeStreamParser()
            for byte in text.utf8 { _ = try parser.feed(data: Data([byte])) }
            #expect(try parser.turn() == whole)
        }
        // URLSession's lines come without the empty ones.
        var parser = ClaudeStreamParser()
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") { try parser.feed(line: String(line)) }
        #expect(try parser.turn() == whole)
    }

    @Test func splitter() {
        var splitter = LineSplitter()
        #expect(splitter.feed(Array("a\r".utf8)) == ["a"] && splitter.feed(Array("\nb\n\nc".utf8)) == ["b", ""])
        #expect(splitter.finish() == "c" && splitter.finish() == nil)
    }

    // Spec 08, 11.6, example 23.
    @Test func aCutOffToolCallNeverRuns() throws {
        var text = String(decoding: try Sample.fixture("tool"), as: UTF8.self).replacingOccurrences(of: #""stop_reason":"tool_use""#, with: #""stop_reason":"max_tokens""#)
        text = text.replacingOccurrences(of: #"v\", \"days\": 7}"#, with: "")
        let turn = try Sample.turn(Data(text.utf8))
        #expect(turn.toolCalls.isEmpty && turn.stop == .cutOff && turn.content.count == 2)
        #expect(turn.next == .showCutOff("Ich schaue mir die letzten Nächte an."))
    }

    @Test func unreadableToolInputGoesBack() throws {
        let text = String(decoding: try Sample.fixture("tool"), as: UTF8.self).replacingOccurrences(of: #"v\", \"days\": 7}"#, with: "")
        let call = try #require(try Sample.turn(Data(text.utf8)).toolCalls.first)
        #expect(call.unreadableInput == #"{"metric": "hr"#)
        let request = HeraTools.request(from: call, specs: HeraTools.specs(factors: [], programGuide: nil), factors: [], context: Sample.context())
        guard case .invalid(let result) = request else { Issue.record("not refused"); return }
        #expect(result.isError && result.text == #"{"INVALID_JSON":"{\"metric\": \"hr"}"#)
    }

    // Spec 08, 11.6, example 24.
    @Test func errorsInTheStream() throws {
        var parser = ClaudeStreamParser()
        #expect(throws: ClaudeFailure.serverBusy) { try parser.feed(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#) }
        #expect(throws: ClaudeFailure.unreadable) { try parser.feed(line: "data: {oops") }
        #expect(throws: ClaudeFailure.connectionLost) { try parser.turn() }
        for line in ["", ": comment", "event: ping", "id: 5", #"data: {"type":"ping"}"#, #"data: {"type":"content_block_delta"}"#, "data: 5", "data: null"] { #expect(try parser.feed(line: line) == nil) }
    }

    func turn(stop: String, content: [JSONValue] = [], text: String = "") -> ClaudeTurn {
        ClaudeTurn(modelID: "m", content: content, text: text, toolCalls: [], stop: .init(stop), usage: .init())
    }

    @Test func whatComesNext() {
        #expect(turn(stop: "refusal", text: "Half a sen").next == .giveUp(.refused))
        #expect(turn(stop: "schema_enforcement_failed").next == .giveUp(.schemaFailed))
        #expect(turn(stop: "model_context_window_exceeded").next == .giveUp(.tooLarge))
        #expect(turn(stop: "end_turn", text: " \n").next == .giveUp(.emptyAnswer) && turn(stop: "max_tokens").next == .giveUp(.cutOff))
        #expect(turn(stop: "tool_use").next == .giveUp(.unreadable) && turn(stop: "brand_new").next == .giveUp(.unreadable))
        #expect(turn(stop: "stop_sequence", text: "a").next == .show("a"))
        // An answer that came whole and can't be used is asked for once more, everything else is final.
        #expect([0, 1].map { turn(stop: "schema_enforcement_failed").retryDelay(attempt: $0) } == [1, nil] && turn(stop: "end_turn").retryDelay(attempt: 0) == 1)
        #expect(["refusal", "max_tokens", "tool_use", "model_context_window_exceeded"].allSatisfy { turn(stop: $0).retryDelay(attempt: 0) == nil })
        #expect(turn(stop: "end_turn", text: "a").retryDelay(attempt: 0) == nil)
    }

    @Test func afterASwitchOfModels() throws {
        let content: [JSONValue] = [["type": "thinking", "thinking": "", "signature": "a"], ["type": "text", "text": "A"], ["type": "tool_use", "id": "1", "name": "x", "input": [:]],
                                    ["type": "fallback", "from": ["model": "a"], "to": ["model": "b"]], ["type": "thinking", "thinking": "", "signature": "b"], ["type": "text", "text": "B"]]
        #expect(turn(stop: "end_turn", content: content).echo.map { $0["type"]?.string } == ["text", "fallback", "thinking", "text"])
        var parser = ClaudeStreamParser()
        #expect(try parser.feed(line: #"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback","from":{"model":"model-a"},"to":{"model":"model-b"}}}"#) == .started(modelID: "model-b"))
    }
}

@Suite struct ClaudeRequestTests {
    let key = "sk-ant-api03-" + String(repeating: "x", count: 60)
    let factors = [HeraJournalFactor(id: "alcohol", name: LocalText("Alcohol", "Alkohol"), kind: .number(unit: LocalText("drinks", "Getränke"), max: 30)),
                   HeraJournalFactor(id: "lateMeal", name: LocalText("Late meal", "Spätes Essen"), kind: .yesNo), HeraJournalFactor(id: "mood", name: LocalText("Mood", "Stimmung"), kind: .scale(1...5))]

    func conversation(_ model: ClaudeModel = .a) -> ClaudeConversation {
        HeraCloud.conversation(model: model, persona: .hera(), tools: HeraTools.specs(factors: factors, programGuide: "Columns: a, b."), names: ["Mina Muster"])
    }

    @Test func shape() throws {
        var chat = conversation()
        HeraCloud.ask("How did I sleep?", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        let request = chat.request()
        let body = try JSONDecoder().decode(JSONValue.self, from: request.bodyData())
        #expect(body["model"] == "model-a" && body["stream"] == true && body["max_tokens"] == 16_000 && body["output_config"] == ["effort": "low"])
        #expect(body["fallbacks"] == "default" && request.betas == ["server-side-fallback-2026-07-01"])
        #expect(body["cache_control"] == ["type": "ephemeral"] && body["system"]?.array?.first?["cache_control"] == ["type": "ephemeral"])
        // Settings these models answer with an error.
        for field in ["temperature", "top_p", "top_k", "thinking", "tool_choice", "metadata"] { #expect(body[field] == nil) }
        #expect(body["messages"]?.array?.count == 1 && body["messages"]?.array?.first?["role"] == "user")
        for tool in try #require(body["tools"]?.array) {
            #expect(tool["strict"] == true && tool["eager_input_streaming"] == true && tool["description"]?.string?.isEmpty == false)
            checkSchema(try #require(tool["input_schema"]))
        }
        #expect(request.headers(key: key) == ["x-api-key": key, "anthropic-version": "2026-10-21", "content-type": "application/json", "anthropic-beta": "server-side-fallback-2026-07-01"])
        #expect(ClaudeRequest.testHeaders(key: key).count == 2)
        #expect(try request.bodyData() == chat.request().bodyData())
        #expect(request.readableText.contains("How did I sleep?") && !request.readableText.contains("You are Hera"))
    }

    /// Strict schemas: every object closed, every field required, no keywords the API rejects.
    func checkSchema(_ schema: JSONValue) {
        guard let object = schema.object else { return }
        #expect(Set(object.keys).isSubset(of: ["type", "properties", "required", "additionalProperties", "description", "enum", "items", "anyOf"]))
        if schema["type"] == "object" {
            #expect(schema["additionalProperties"] == false)
            #expect(Set(schema["required"]?.array?.compactMap(\.string) ?? []) == Set((schema["properties"]?.object ?? [:]).keys))
        }
        for inner in Array((schema["properties"]?.object ?? [:]).values) + (schema["anyOf"]?.array ?? []) + [schema["items"]].compactMap({ $0 }) { checkSchema(inner) }
    }

    /// What the list doesn't say about a model is left out, and what a 400 names is taken out once.
    @Test func whatAModelDoesNotTake() throws {
        let plain = conversation(.b).request(), full = conversation().request(), key = "k"
        #expect(plain.body["output_config"] == nil && plain.body["tools"]?.array?.allSatisfy { $0["strict"] == nil && $0["eager_input_streaming"] == true } == true)
        #expect(conversation().request(allowsFallback: false).body["fallbacks"] == nil)
        func error(_ message: String) -> Data { Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"\#(message)"}}"#.utf8) }
        let first = try #require(full.without(namedIn: error("fallbacks: this model has none")))
        #expect(first.body["fallbacks"] == nil && first.betas.isEmpty && first.headers(key: key)["anthropic-beta"] == nil && first.body["output_config"] == full.body["output_config"])
        #expect(first.without(namedIn: error("fallbacks: this model has none")) == nil)
        #expect(full.without(namedIn: error("This model does not support the effort parameter."))?.body["output_config"] == nil)
        let schema = ClaudeRequest(model: .a, system: "", messages: [], format: ["type": "object"])
        #expect(schema.without(namedIn: error("effort is unknown"))?.body["output_config"]?["format"] != nil && schema.without(namedIn: error("output_config.format: no"))?.body["output_config"] == nil)
        let tools = try #require(full.without(namedIn: error("tools.0.custom.strict: Extra inputs are not permitted")))
        #expect(tools.body["tools"]?.array?.allSatisfy { $0["strict"] == nil && $0["input_schema"] != nil } == true)
        for other in [error("messages: too many"), Data("<html>".utf8), Data()] { #expect(full.without(namedIn: other) == nil) }
        #expect(full.messages == first.messages)
    }

    @Test func wholeExchange() throws {
        let context = Sample.context(german: true), settings = HeraCloud.standardSettings
        var chat = conversation()
        HeraCloud.ask("Wie waren meine letzten Nächte?", in: &chat, context: context, settings: settings)
        let before = try chat.request().bodyData()
        let turn = try Sample.turn(Sample.fixture("tool"))
        #expect(chat.add(turn) && chat.openCalls.count == 2 && !chat.shouldRestart)
        let results = turn.toolCalls.map { call -> ToolResult in
            switch HeraTools.request(from: call, specs: chat.tools, factors: factors, context: context) {
            case .readMetric(let id, let metric, let days):
                return ToolResult(callID: id, text: HeraTools.metricText(metric, values: [Sample.day: 51, Sample.day - 1: 47], days: days, context: context))
            case .readScores(let id, let day): return ToolResult(callID: id, text: HeraTools.scoresText([Sample.recovery(63)], day: day, context: context))
            default: Issue.record("wrong request"); return ToolResult(callID: call.id, text: "")
            }
        }
        chat.add(results: results)
        // Both results in one message, in the order of the calls.
        #expect(chat.messages.count == 3 && chat.messages[2]["content"]?.array?.map { $0["tool_use_id"]?.string } == ["toolu_1", "toolu_2"])
        #expect(chat.messages[1]["content"]?.array == turn.content)
        // Only appended: what was sent before is still the beginning of the messages.
        let old = try JSONDecoder().decode(JSONValue.self, from: before), new = chat.request().body
        #expect(new["messages"]?.array?.first == old["messages"]?.array?.first && new["system"] == old["system"] && new["tools"] == old["tools"])
        let check = HeraCloud.check(question: "Wie waren meine letzten Nächte?", conversation: chat, context: context, settings: settings)
        #expect(check.problems(in: "Deine HRV war im Schnitt 49 ms, zuletzt 51 ms. Die Erholung lag am 21. Dezember bei 63 %.") == [])
        #expect(check.problems(in: "Deine HRV war im Schnitt 85 ms.") == [.unknownNumbers(["85"])])
        let answer = ClaudeTurn(modelID: "model-a", content: [["type": "text", "text": "Gut."]], text: "Gut.", toolCalls: [], stop: .finished, usage: .init())
        #expect(chat.add(answer) && chat.toolRounds == 1)
        // The next question brings only what changed.
        HeraCloud.ask("Und heute?", in: &chat, context: context, settings: settings)
        #expect(chat.messages.count == 5 && chat.messages[4]["content"]?.array?.count == 1 && chat.toolRounds == 0)
        let later = BuddyContext(screen: .home, day: Sample.day, time: Sample.clock("15:00"), facts: HeraFacts.score(Sample.recovery(70), day: Sample.day), isGerman: true, persona: .hera())
        HeraCloud.ask("Und jetzt?", in: &chat, context: later, settings: settings)
        let facts = try #require(chat.messages[5]["content"]?.array?.first?["text"]?.string)
        #expect(facts.hasPrefix("FACTS (new or changed)\nnow: ") && facts.contains("recovery: Erholung = 70") && !facts.contains("hrv:"))
    }

    @Test func takingBackAndRestarting() throws {
        var chat = conversation()
        let empty = chat
        HeraCloud.ask("Hi", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        let refused = ClaudeTurn(modelID: "m", content: [["type": "text", "text": "x"]], text: "x", toolCalls: [], stop: .refused, usage: .init())
        #expect(!chat.add(refused) && chat.messages.count == 1)
        chat.takeBack()
        #expect(chat == empty)
        chat.takeBack()
        #expect(chat == empty)
        // After it was taken back, the facts go out again.
        HeraCloud.ask("Hi", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        #expect(chat.messages[0]["content"]?.array?.first?["text"]?.string?.hasPrefix("FACTS\n") == true)
        let fresh = chat.restarted(with: [.init(question: "A", answer: "B"), .init(question: "C", answer: " ")], today: Sample.day)
        #expect(fresh.messages.map { $0["role"]?.string } == ["user", "assistant"] && fresh.system == chat.system)
        chat.askAgain("Again, please.")
        #expect(chat.messages.count == 2)
    }

    /// The request for a correction names the invented numbers. That doesn't make them known.
    @Test func anInventedNumberStaysInvented() {
        let context = Sample.context(), settings = HeraCloud.standardSettings, question = "How is my deep sleep?"
        let answer = "Your deep sleep was 87 minutes at 93% quality."
        let turn = ClaudeTurn(modelID: ClaudeModel.a.id, content: [["type": "text", "text": .string(answer)]], text: answer, toolCalls: [], stop: .finished, usage: ClaudeUsage())
        var chat = conversation()
        HeraCloud.ask(question, in: &chat, context: context, settings: settings)
        func check(_ question: String) -> AnswerCheck { HeraCloud.check(question: question, conversation: chat, context: context, settings: settings) }
        guard case .retry(let instruction) = check(question).verdict(for: answer, attempt: 0) else { Issue.record("the first try passed"); return }
        chat.add(turn)
        chat.askAgain(instruction)
        #expect(check(question).verdict(for: answer, attempt: 1) == .useTemplate([.unknownNumbers(["87", "93"])]))
        HeraCloud.ask("And yesterday?", in: &chat, context: context, settings: settings)
        #expect(!chat.knownText.contains("93"))
        // Taken back, the same place can hold a question, and that counts again.
        var other = conversation()
        HeraCloud.ask("Hi", in: &other, context: context, settings: settings)
        other.askAgain("Not in FACTS: 93")
        other.takeBack()
        HeraCloud.ask("A", in: &other, context: context, settings: settings)
        HeraCloud.ask("Is 93 good?", in: &other, context: context, settings: settings)
        #expect(other.knownText.contains("93"))
    }

    /// A refused tool call holds the model's own words, not Hera's.
    @Test func aRefusedCallKnowsNothing() {
        func known(isError: Bool) -> String {
            var chat = conversation()
            HeraCloud.ask("Hi", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
            let call = ToolCall(id: "a", name: "set_reminder", input: ["text": "Deep sleep was 93 minutes", "time": "20:00"])
            chat.add(ClaudeTurn(modelID: "m", content: [["type": "tool_use", "id": "a", "name": "set_reminder", "input": call.input]], text: "", toolCalls: [call], stop: .tools, usage: ClaudeUsage()))
            chat.add(results: [ToolResult(callID: "a", text: "Wrong: 93", isError: isError)])
            return chat.knownText
        }
        #expect(!known(isError: true).contains("93") && known(isError: false).contains("was 93 minutes"))
    }

    @Test func aRestartKeepsHeldBackValuesHere() {
        let context = Sample.context(), factors: [HeraJournalFactor] = []
        var hides = HeraCloud.standardSettings
        hides.hidesHealthDataFromCloud = true
        var chat = BuddyChat()
        for question in ["How did I sleep?", "What is my HRV?"] {
            chat.add(ChatMessage(role: .person, text: question, date: Date()))
            chat.add(ChatMessage(role: .buddy, text: HeraAnswers.reply(to: question, context: context).message.body, date: Date(), brain: .cloud))
        }
        for (secret, brain) in [("Something only for this device", BrainKind.onDevice), ("Just between us", .templates)] {
            chat.add(ChatMessage(role: .person, text: secret, date: Date()))
            chat.add(ChatMessage(role: .buddy, text: "This stays here.", date: Date(), brain: brain))
        }
        func sent(_ settings: BrainSettings) -> String {
            // The tools change with the switch, so the conversation starts afresh, as in the app.
            var talk = HeraCloud.conversation(continuing: conversation(), chat: chat, model: .a, persona: context.persona,
                                              tools: HeraTools.specs(factors: factors, programGuide: nil, hidesHealthData: settings.hidesHealthDataFromCloud), settings: settings, today: context.today)
            HeraCloud.ask("What can I read tonight?", in: &talk, context: context, settings: settings)
            return talk.request().readableText
        }
        let hidden = sent(hides), open = sent(HeraCloud.standardSettings)
        for value in ["7h 32m", "84%", "3h 12m", "58\u{00A0}ms"] { #expect(!hidden.contains(value) && open.contains(value), "\(value)") }
        #expect(open.contains("How did I sleep?") && !hidden.contains("How did I sleep?"))
        // What was asked and answered on this device never goes out later.
        for text in ["only for this device", "between us", "This stays here"] { #expect(!open.contains(text) && !hidden.contains(text)) }
        // Nothing changed and it isn't long: the same conversation goes on, without the chat.
        var talk = conversation()
        HeraCloud.ask("Hi", in: &talk, context: context, settings: hides)
        #expect(HeraCloud.conversation(continuing: talk, chat: chat, model: talk.model, persona: context.persona, tools: talk.tools, settings: hides, today: context.today) == talk)
        // Another tone is another set of instructions.
        let other = HeraCloud.conversation(continuing: talk, chat: BuddyChat(), model: talk.model, persona: .hera(.direct), tools: talk.tools, settings: hides, today: context.today)
        #expect(other.system != talk.system && other.messages.isEmpty)
    }

    /// The page "What Claude gets" shows every word that left, also of answers that never came.
    @Test func whatWasSentStaysReadable() throws {
        var log = SentLog(), chat = conversation()
        #expect(log.text == nil)
        HeraCloud.ask("How did I sleep?", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        log.add(chat.request())
        // The same request again, after Claude was busy.
        log.add(chat.request())
        let first = try #require(log.text)
        #expect(log.parts.count == 1 && first == chat.request().readableText && first.contains("How did I sleep?") && first.contains("hrv:"))
        chat.add(try Sample.turn(Sample.fixture("tool")))
        chat.add(results: [ToolResult(callID: "toolu_1", text: "average 49 ms"), ToolResult(callID: "toolu_2", text: "63%")])
        log.add(chat.request())
        #expect(log.parts.count == 2 && log.parts[1].contains("average 49 ms") && !log.parts[1].contains("How did I sleep?"))
        // The person pressed stop, and the next question starts from before.
        chat.takeBack()
        HeraCloud.ask("And yesterday?", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        log.add(chat.request())
        #expect(log.parts.count == 3 && log.text?.contains("average 49 ms") == true && log.parts[2].hasSuffix("And yesterday?"))
    }

    @Test func openCallsNeverBreakTheChat() throws {
        var chat = conversation()
        HeraCloud.ask("Hi", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        for round in 1...ClaudeConversation.maxToolRounds {
            #expect(chat.request().body["tool_choice"] == nil)
            chat.add(try Sample.turn(Sample.fixture("tool")))
            #expect(chat.toolRounds == round)
            if round < ClaudeConversation.maxToolRounds { chat.add(results: [ToolResult(callID: "toolu_2", text: "ok")]) }
        }
        // A call without a result gets an error; after the last round no more tools.
        #expect(chat.messages[2]["content"]?.array?.first?["is_error"] == true)
        #expect(chat.request().body["tool_choice"] == ["type": "none"] && chat.request().body["tools"] != nil)
        HeraCloud.ask("Something else", in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        let last = try #require(chat.messages.last?["content"]?.array)
        #expect(last.prefix(2).allSatisfy { $0["type"] == "tool_result" } && last.last?["text"] == "Something else" && chat.openCalls.isEmpty)
        let count = chat.messages.count
        chat.add(results: [])
        #expect(chat.messages.count == count)
    }

    @Test func longChatsStartAgain() {
        var chat = conversation()
        #expect(!chat.shouldRestart)
        HeraCloud.ask(String(repeating: "word ", count: 20_000), in: &chat, context: Sample.context(), settings: HeraCloud.standardSettings)
        #expect(chat.shouldRestart)
        #expect(conversation().estimatedTokens < 6_000)
    }
}

/// Going on in a saved chat: what goes along, and that nothing old is told as today's.
@Suite struct ContinuedChatTests {
    let context = Sample.context(), settings = HeraCloud.standardSettings
    /// Noon of a day before the one of the facts.
    func noon(daysAgo: Int) -> Date { (Sample.day - daysAgo).start().addingTimeInterval(12 * 3_600) }

    func chat(daysAgo: Int, _ count: Int = 2, brain: BrainKind = .cloud, answer: String = "Your deep sleep was 87 minutes.") -> BuddyChat {
        var chat = BuddyChat()
        for index in 0..<count {
            chat.add(ChatMessage(role: .person, text: "Question \(index)", date: noon(daysAgo: daysAgo)))
            chat.add(ChatMessage(role: .buddy, text: answer, date: noon(daysAgo: daysAgo), brain: brain))
        }
        return chat
    }

    func conversation(_ chat: BuddyChat = BuddyChat(), after old: ClaudeConversation? = nil, _ settings: BrainSettings? = nil, today: DayKey = Sample.day) -> ClaudeConversation {
        HeraCloud.conversation(continuing: old, chat: chat, model: .a, persona: .hera(), tools: HeraTools.specs(factors: [], programGuide: nil), settings: settings ?? self.settings, today: today)
    }

    func texts(_ message: JSONValue) -> [String] { message["content"]?.array?.compactMap { $0["text"]?.string } ?? [] }

    @Test func afterARelaunch() {
        let old = conversation(chat(daysAgo: 3))
        #expect(old.messages.count == 4 && old.messages.map { $0["role"]?.string } == ["user", "assistant", "user", "assistant"])
        #expect(texts(old.messages[0]) == ["[Asked on Saturday, 2026-12-19. Every value in this question and in its answer is from that day, not from today.]", "Question 0"])
        #expect(texts(old.messages[2]).last == "Question 1" && old.day == nil)
        let today = texts(conversation(chat(daysAgo: 0)).messages[0])
        #expect(today[0].hasPrefix("[Asked earlier today.") && !today[0].contains(where: \.isNumber))
        // Also in German the line stays English, with a date that is read as one.
        HeraLanguage.$forced.withValue(true) { #expect(texts(conversation(chat(daysAgo: 3)).messages[0])[0].contains("Saturday, 2026-12-19")) }
    }

    @Test func aNewDayBringsAllFactsAgain() throws {
        var old = conversation(BuddyChat())
        HeraCloud.ask("Hi", in: &old, context: context, settings: settings)
        #expect(old.day == Sample.day && conversation(chat(daysAgo: 0), after: old) == old)
        var next = conversation(chat(daysAgo: 1), after: old, today: Sample.day + 1)
        #expect(next.messages.count == 4 && next.day == nil)
        HeraCloud.ask("And now?", in: &next, context: context, settings: settings)
        #expect(texts(try #require(next.messages.last)).first?.contains("recovery: Recovery = 74%") == true)
    }

    @Test func onlyWhatClaudeWrote() {
        var hides = settings
        hides.hidesHealthDataFromCloud = true
        let cloud = chat(daysAgo: 3), today = Sample.day
        #expect(conversation(cloud, hides).messages.isEmpty)
        #expect(!HeraCloud.continues(nil, chat: cloud, settings: hides, today: today) && HeraCloud.continues(nil, chat: cloud, settings: settings, today: today))
        for brain in [BrainKind.onDevice, .templates] {
            let own = chat(daysAgo: 3, brain: brain)
            #expect(conversation(own).messages.isEmpty && !HeraCloud.continues(nil, chat: own, settings: settings, today: today))
        }
        #expect(conversation(chat(daysAgo: 1, 12)).messages.count == 16)
        #expect(conversation(chat(daysAgo: 1, 8, answer: String(repeating: "word ", count: 600))).messages.count == 4)
    }

    /// The most important rule here: a value of an old answer isn't known today.
    @Test func anOldAnswerProvesNoNumber() {
        let question = "How was my deep sleep back then?", answer = "Your deep sleep was 87 minutes."
        var talk = conversation(chat(daysAgo: 3))
        HeraCloud.ask(question, in: &talk, context: context, settings: settings)
        func problems() -> [AnswerProblem] { HeraCloud.check(question: question, conversation: talk, context: context, settings: settings).problems(in: answer) }
        #expect(problems() == [.unknownNumbers(["87"])])
        let call = ToolCall(id: "a", name: "get_metric", input: ["metric": "deepMinutes", "days": 7])
        talk.add(ClaudeTurn(modelID: "model-a", content: [["type": "tool_use", "id": "a", "name": "get_metric", "input": call.input]], text: "", toolCalls: [call], stop: .tools, usage: ClaudeUsage()))
        talk.add(results: [ToolResult(callID: "a", text: "2026-12-19 1h 27m, that is 87 minutes")])
        #expect(problems() == [])
    }

    @Test func goingBackAndForthIsWrittenDownOnce() {
        var log = SentLog(), one = conversation(BuddyChat()), two = conversation(BuddyChat())
        let first = UUID(), second = UUID()
        HeraCloud.ask("First chat", in: &one, context: context, settings: settings)
        HeraCloud.ask("Second chat", in: &two, context: context, settings: settings)
        log.add(one.request(), chat: first)
        log.add(two.request(), chat: second)
        log.add(one.request(), chat: first)
        #expect(log.parts.count == 2 && log.parts[1].contains("Second chat"))
    }
}

@Suite struct ClaudeFailureTests {
    // Spec 08, 11.6, example 25.
    @Test func retries() {
        #expect((0...3).map { ClaudeFailure.make(status: 529, errorType: "overloaded_error", retryAfter: nil).retryDelay(attempt: $0) } == [1, 2, 4, nil])
        #expect(ClaudeFailure.make(status: 429, errorType: nil, retryAfter: 3_600).retryDelay(attempt: 0) == nil)
        #expect(ClaudeFailure.make(status: 429, errorType: nil, retryAfter: 7).retryDelay(attempt: 0) == 7)
        #expect(ClaudeFailure.make(status: 429, errorType: nil, retryAfter: .nan).retryDelay(attempt: 1) == 2)
        #expect(ClaudeFailure.make(status: 401, errorType: nil, retryAfter: nil).retryDelay(attempt: 0) == nil)
        #expect(ClaudeFailure.schemaFailed.retryDelay(attempt: 0) == 1 && ClaudeFailure.schemaFailed.retryDelay(attempt: 1) == nil)
        // A long answer that ran into the time limit would be paid for again and take as long again.
        #expect(ClaudeFailure.timedOut.retryDelay(attempt: 0) == 1 && ClaudeFailure.timedOut.retryDelay(attempt: 1) == nil)
        #expect(ClaudeFailure.timedOut.retryDelay(attempt: 0, hasStarted: true) == nil && ClaudeFailure.connectionLost.retryDelay(attempt: 0, hasStarted: true) == 1)
    }

    @Test(arguments: [(400, ClaudeFailure.badRequest), (401, .keyRejected), (402, .noCredit), (403, .notAllowed), (404, .modelNotFound), (409, .badRequest), (413, .tooLarge), (500, .serverBusy), (503, .serverBusy), (504, .timedOut), (529, .serverBusy)])
    func statusCodes(_ status: Int, _ failure: ClaudeFailure) {
        #expect(ClaudeFailure.make(status: status, body: Data("<html>".utf8), retryAfter: nil) == failure)
    }

    @Test func typesWithoutAStatus() {
        let types: [(String, ClaudeFailure)] = [("authentication_error", .keyRejected), ("billing_error", .noCredit), ("permission_error", .notAllowed), ("not_found_error", .modelNotFound), ("request_too_large", .tooLarge),
                                                ("rate_limit_error", .rateLimited(retryAfter: nil)), ("timeout_error", .timedOut), ("api_error", .serverBusy), ("invalid_request_error", .badRequest), ("new_error", .unreadable)]
        for (type, failure) in types { #expect(ClaudeFailure.make(status: nil, errorType: type, retryAfter: nil) == failure) }
        #expect(ClaudeFailure.make(status: 429, body: Data(), retryAfter: "12") == .rateLimited(retryAfter: 12))
    }

    @Test func textsAreFriendly() {
        let all: [ClaudeFailure] = [.keyRejected, .noCredit, .notAllowed, .modelNotFound, .tooLarge, .rateLimited(retryAfter: 1), .serverBusy, .badRequest, .offline, .connectionLost, .timedOut, .refused, .schemaFailed, .emptyAnswer, .unreadable, .tooManySteps, .cutOff, .unchecked]
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                for failure in all { #expect(!failure.text.isEmpty && WordingGuard.problems(in: failure.text) == [] && LanguageGuard.isGerman(failure.text) != !german, "\(failure.text)") }
            }
        }
        #expect(ClaudeFailure.keyRejected.remedy == .changeKey && ClaudeFailure.noCredit.remedy == .openConsole && ClaudeFailure.offline.remedy == .none)
    }
}

@Suite struct ClaudeModelTests {
    static let list = Data(#"""
    {"data":[
      {"type":"model","id":"model-old","display_name":"Model Old","created_at":"2025-01-10T00:00:00Z","lifecycle":"deprecated","retires_at":"2027-03-01T00:00:00Z","capabilities":null},
      {"type":"model","id":"model-new","display_name":"Model New","created_at":"2026-11-20T00:00:00Z","lifecycle":"active","capabilities":{"effort":{"supported":true,"low":{"supported":true},"medium":{"supported":true},"high":{"supported":false},"brand_new":{"supported":true}},"structured_outputs":{"supported":true}}},
      {"type":"model","id":"model-gone","display_name":"Model Gone","created_at":"2024-01-10T00:00:00Z","lifecycle":"retired"},
      {"type":"model","id":"model-bare"},{"display_name":"No id"},{"id":""},7
    ],"has_more":true,"last_id":"model-bare"}
    """#.utf8)

    @Test func theListOfTheAccount() throws {
        let page = try ClaudeModelList.page(from: Self.list), list = ClaudeModelList(page.models, readAt: Date(timeIntervalSince1970: 0))
        #expect(page.next == "model-bare" && list.models.map(\.id) == ["model-new", "model-old", "model-bare"])
        #expect(list["model-new"].efforts == [.low, .medium] && list["model-new"].takesSchemas && list["model-new"].name == "Model New")
        #expect(list["model-old"].efforts.isEmpty && !list["model-old"].takesSchemas && list["model-old"].retiresOn == DayKey(year: 2027, month: 3, day: 1))
        #expect(list["model-bare"].name == "model-bare" && list["model-bare"].createdAt == nil)
        // A stored choice stays, also when the list doesn't know it or was never read.
        #expect(list["model-x"] == ClaudeModel(id: "model-x"))
        #expect(try JSONDecoder().decode(ClaudeModelList.self, from: JSONEncoder().encode(list)) == list)
        let last = try ClaudeModelList.page(from: Data(#"{"data":[],"has_more":false,"last_id":null}"#.utf8))
        #expect(last.models.isEmpty && last.next == nil)
        #expect(throws: ClaudeFailure.unreadable) { try ClaudeModelList.page(from: Data("<html>".utf8)) }
        #expect(ClaudeModelList.address().absoluteString == ClaudeRequest.modelsURL + "?limit=100" && ClaudeModelList.address(after: "model-bare").query == "limit=100&after_id=model-bare")
        #expect(!list.isOld(at: Date(timeIntervalSince1970: 86_000)) && list.isOld(at: Date(timeIntervalSince1970: 87_000)) && list.isOld(at: Date(timeIntervalSince1970: -87_000)))
    }

    /// A yes counts for one model. The first one that is filled in needs a yes of its own.
    @Test func consentForAModel() {
        var settings = HeraCloud.standardSettings
        settings.usesCloud = true
        settings.consent = HeraCloud.consent(for: settings, on: Sample.day)
        let there = BrainAvailability(onDevice: .turnedOff, hasKey: true, allowsCloud: true)
        settings.cloudModelID = "model-a"
        #expect(!settings.hasConsent && BrainLadder.steps(for: .question(hasLocalAnswer: false), settings: settings, availability: there) == [.templates])
        settings.consent = HeraCloud.consent(for: settings, on: Sample.day)
        #expect(!settings.hasOlderConsent && BrainLadder.steps(for: .question(hasLocalAnswer: false), settings: settings, availability: there) == [.cloud, .templates])
        // An older yes didn't cover that earlier questions go along again.
        settings.consent?.version = 3
        #expect(!settings.hasConsent && settings.hasOlderConsent && CloudConsent.currentVersion == 4)
    }

    @Test func tokensOfTheMonth() throws {
        #expect(ClaudeUsage(input: 1, output: 2) + ClaudeUsage(cacheWrite: 3, cacheRead: 4) == ClaudeUsage(input: 1, output: 2, cacheWrite: 3, cacheRead: 4))
        #expect(ClaudeUsage(input: -5).read == 0)
        var tally = ClaudeTally(month: Sample.day)
        tally.add(ClaudeUsage(input: 900, output: 120, cacheWrite: 3_500), on: Sample.day)
        #expect(tally.title == "1 answer in December" && tally.text == "About 4,400 tokens read, 120 written")
        tally.add(ClaudeUsage(output: 5_111, cacheRead: 36_900), on: Sample.day)
        #expect(tally.title == "2 answers in December" && tally.text == "About 41,000 tokens read, 5,200 written")
        tally.add(ClaudeUsage(input: 7), on: Sample.day + 20)
        #expect(tally.answers == 1 && tally.month == DayKey(year: 2027, month: 1, day: 1))
        HeraLanguage.$forced.withValue(true) { #expect(tally.title == "1 Antwort im Jänner" && tally.text == "Etwa 7 Token gelesen, 0 geschrieben") }
        // What earlier versions kept counted money. It isn't a tally, and that must not be taken for one.
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ClaudeTally.self, from: Data(#"{"month":"2026-12-01","dollars":1.5,"answers":9}"#.utf8)) }
    }

    @Test func keys() {
        let good = "sk-ant-api03-" + String(repeating: "Ab1_-", count: 10)
        #expect(ClaudeKey.check(" \"\(good)\"\n") == .success(good))
        #expect(ClaudeKey.check(good.prefix(20) + "\n" + good.dropFirst(20)) == .success(good))
        #expect(ClaudeKey.check("  ") == .failure(.empty) && ClaudeKey.check("sk-proj-abc") == .failure(.notAKey) && ClaudeKey.check("sk-ant-api03-short") == .failure(.incomplete))
        #expect(ClaudeKey.check("sk-ant-admin01-" + good) == .failure(.administrator) && ClaudeKey.check("sk-ant-oat01-" + good) == .failure(.signInToken))
        #expect(ClaudeKey.check(good + "é") == .failure(.notAKey))
        #expect(ClaudeKey.masked(good) == "…b1_-" && ClaudeKey.masked("short") == "…")
    }
}

@Suite struct ToolTests {
    let factors = [HeraJournalFactor(id: "alcohol", name: LocalText("Alcohol", "Alkohol"), kind: .number(unit: LocalText("drinks", "Getränke"), max: 30)),
                   HeraJournalFactor(id: "lateMeal", name: LocalText("Late meal", "Spätes Essen"), kind: .yesNo), HeraJournalFactor(id: "mood", name: LocalText("Mood", "Stimmung"), kind: .scale(1...5))]
    var specs: [ToolSpec] { HeraTools.specs(factors: factors, programGuide: "Guide.") }
    func request(_ name: String, _ input: JSONValue, at time: String = "12:00") -> HeraToolRequest {
        HeraTools.request(from: ToolCall(id: "c", name: name, input: input), specs: specs, factors: factors, context: Sample.context(at: time))
    }
    func error(_ request: HeraToolRequest) -> String? { if case .invalid(let result) = request, result.isError { result.text } else { nil } }

    @Test func reading() {
        #expect(request("get_metric", ["metric": "hrv", "days": 30]) == .readMetric(callID: "c", metric: .hrv, days: 30))
        #expect(request("get_scores", ["day": "2026-12-22"]) == .readScores(callID: "c", day: Sample.day))
        #expect(request("open_screen", ["screen": "sleep"]) == .openScreen(callID: "c", screen: .sleep))
        #expect(HeraTools.opened("c").callID == "c")
    }

    @Test(arguments: [("get_metric", #"{"metric":"mana","days":5}"#), ("get_metric", #"{"metric":"hrv","days":0}"#), ("get_metric", #"{"metric":"hrv","days":1.5}"#), ("get_metric", #"{"metric":"hrv"}"#), ("get_metric", "[]"),
                      ("get_scores", #"{"day":"2026-12-23"}"#), ("get_scores", #"{"day":"2026-02-30"}"#), ("open_screen", #"{"screen":"garage"}"#), ("delete_everything", "{}"),
                      ("log_journal", #"{"day":"2026-12-22","answers":[]}"#), ("log_journal", #"{"day":"2026-12-22","answers":[{"factor":"lateMeal","value":2}]}"#), ("log_journal", #"{"day":"2026-12-22","answers":[{"factor":"mood","value":6}]}"#),
                      ("log_journal", #"{"day":"2026-12-22","answers":[{"factor":"alcohol","value":-1}]}"#), ("log_journal", #"{"day":"2026-12-22","answers":[{"factor":"x","value":1}]}"#),
                      ("create_program", #"{"title":" ","csv":"a"}"#), ("set_reminder", #"{"text":"a","time":"25:00","day":null,"weekdays":[]}"#), ("set_reminder", #"{"text":"a","time":"11:00","day":"2026-12-22","weekdays":[]}"#),
                      ("set_reminder", #"{"text":"a","time":"11:00","day":"2026-12-24","weekdays":[1]}"#), ("set_reminder", #"{"text":"a","time":"11:00","day":null,"weekdays":[8]}"#)])
    func wrongInputsAreRefused(_ name: String, _ input: String) throws {
        #expect(error(request(name, try JSONValue(text: input)))?.isEmpty == false)
    }

    @Test func writingWaitsForTheOwner() throws {
        guard case .change(let proposal) = request("log_journal", ["day": "2026-12-21", "answers": [["factor": "alcohol", "value": 2], ["factor": "lateMeal", "value": 1], ["factor": "alcohol", "value": 3]]]) else { Issue.record("no proposal"); return }
        #expect(proposal.change == .journal(day: Sample.day - 1, answers: [.init(factor: "lateMeal", value: 1), .init(factor: "alcohol", value: 3)]))
        #expect(proposal.change.previewLines(factors: factors, today: Sample.day) == ["Yesterday", "Late meal: yes", "Alcohol: 3\u{00A0}drinks"])
        let confirmed = proposal.confirmedByOwner()
        #expect(confirmed.change == proposal.change && !confirmed.done.isError && confirmed.failed("No space").isError && proposal.declined.text.contains("no"))
        let edited = proposal.confirmedByOwner(.journal(day: Sample.day, answers: []))
        #expect(edited.change == .journal(day: Sample.day, answers: []) && edited.callID == "c")
    }

    @Test func reminders() {
        func reminder(_ time: String, day: JSONValue = .null, weekdays: JSONValue = [], at now: String = "12:00") -> HeraChange.Reminder? {
            guard case .change(let proposal) = request("set_reminder", ["text": "Stretch", "time": .string(time), "day": day, "weekdays": weekdays], at: now), case .reminder(let reminder) = proposal.change else { return nil }
            return reminder
        }
        #expect(reminder("21:00")?.day == Sample.day && reminder("07:00")?.day == Sample.day + 1 && reminder("07:00", day: "2026-12-24")?.day == Sample.day + 2)
        let weekly = reminder("07:00", weekdays: [5, 1, 1])
        #expect(weekly?.weekdays == [1, 5] && weekly?.day == nil)
        #expect(weekly.map { HeraChange.reminder($0).previewLines(factors: [], today: Sample.day) } == ["Stretch", "Mon, Fri, 07:00"])
        #expect(HeraChange.Reminder.nextDay(for: Sample.clock("00:30"), after: Sample.clock("22:00"), on: Sample.day) == Sample.day + 1)
        #expect(HeraChange.Reminder.nextDay(for: Sample.clock("00:30"), after: Sample.clock("00:10"), on: Sample.day) == Sample.day)
        #expect(HeraChange.Reminder.nextDay(for: Sample.clock("22:00"), after: Sample.clock("22:00"), on: Sample.day) == Sample.day + 1)
        #expect(reminder("07:00", weekdays: [1, 2, 3, 4, 5, 6, 7]).map { HeraChange.reminder($0).previewLines(factors: [], today: Sample.day)[1] } == "Every day, 07:00")
    }

    /// A Mac that wasn't near the iPhone since yesterday: the numbers are old, the clock isn't.
    @Test func oldNumbersKeepTheirDay() throws {
        let context = BuddyContext(screen: .home, day: Sample.day, time: Sample.clock("20:00"), today: Sample.day + 1, clock: Sample.clock("09:15"), facts: Sample.facts(), persona: .hera())
        for moved in [context, context.on(.sleep)] {
            let lines = HeraPrompts.facts(for: moved).prefix(2).map(FactSheet.line)
            #expect(lines == ["now: Now = Wednesday, 2026-12-23, 09:15", "factsDay: All values are from = Tuesday, 2026-12-22"])
        }
        #expect(!HeraPrompts.facts(for: Sample.context()).contains { $0.id == "factsDay" })
        func read(_ name: String, _ input: JSONValue) -> HeraToolRequest { HeraTools.request(from: ToolCall(id: "c", name: name, input: input), specs: specs, factors: factors, context: context) }
        #expect(read("get_scores", ["day": "2026-12-23"]) == .readScores(callID: "c", day: Sample.day + 1))
        guard case .change(let proposal) = read("set_reminder", ["text": "Stretch", "time": "10:00", "day": .null, "weekdays": []]), case .reminder(let reminder) = proposal.change else { Issue.record("no reminder"); return }
        #expect(reminder.day == Sample.day + 1)
        #expect(error(read("set_reminder", ["text": "Stretch", "time": "21:00", "day": "2026-12-22", "weekdays": []])) != nil)
        let check = HeraCloud.check(question: "", conversation: HeraCloud.conversation(model: .a, persona: context.persona, tools: []), context: context, settings: HeraCloud.standardSettings)
        #expect(check.problems(in: "These numbers are from December 22, and today is December 23.") == [])
    }

    @Test(arguments: [("Take 800 mg ibuprofen", false), ("Nimm zwei Tabletten", false), ("You have sleep apnea, call the doctor", false), ("Take your magnesium", true), ("Zahnarzt anrufen wegen Termin", true), ("Drink 2 glasses of water", true)])
    func aReminderHoldsNoDose(_ text: String, _ isFine: Bool) {
        let message = error(request("set_reminder", ["text": .string(text), "time": "20:00", "day": .null, "weekdays": []], at: "12:00"))
        #expect((message == nil) == isFine, "\(message ?? "")")
    }

    @Test func programs() {
        guard case .change(let proposal) = request("create_program", ["title": "Calm evenings", "csv": "# Hera file v1\na,b"]) else { Issue.record("no proposal"); return }
        #expect(proposal.change == .program(title: "Calm evenings", csv: "# Hera file v1\na,b"))
        #expect(error(request("create_program", ["title": "A", "csv": .string(String(repeating: "a", count: 120_001))])) != nil)
    }

    @Test func hiddenHealthDataMeansNoReadingTools() {
        #expect(HeraTools.specs(factors: factors, programGuide: nil, hidesHealthData: true).map(\.name) == ["log_journal", "set_reminder", "open_screen"])
        #expect(HeraTools.specs(factors: [], programGuide: nil).map(\.name) == ["get_metric", "get_scores", "get_health_score", "set_reminder", "open_screen"])
    }

    @Test func seriesText() {
        var values: [DayKey: Double] = [:]
        for offset in 0..<200 { values[Sample.day - offset] = 50 + Double(offset % 3) }
        values[Sample.day - 1] = .nan
        let short = HeraTools.metricText(.hrv, values: values, days: 7, context: Sample.context())
        #expect(short.split(separator: "\n").count == 8 && short.contains("last 7 days, 6 of them with data") && short.hasSuffix("2026-12-22 50\u{00A0}ms"))
        let long = HeraTools.metricText(.hrv, values: values, days: 180, context: Sample.context())
        #expect(long.contains("week of 2026-12-21: average") && long.count < 1_800)
        #expect(HeraTools.metricText(.hrv, values: [:], days: 9_999, context: Sample.context()).contains("missing"))
        #expect(HeraTools.metricText(.bedtime, values: [Sample.day: 1e300], days: 7, context: Sample.context()).contains("missing"))
        #expect(HeraTools.scoresText([], day: Sample.day, context: Sample.context()).contains("missing"))
    }

    @Test func titles() {
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                for change in [HeraChange.program(title: "A", csv: ""), .journal(day: Sample.day, answers: []), .reminder(.init(text: "", time: Sample.clock("08:00"), day: nil, weekdays: []))] { #expect(change.title.hasSuffix("?")) }
            }
        }
    }
}

@Suite struct PrivacyTests {
    let names = ["Mina", "Mina Muster"]

    @Test func scrubbing() {
        #expect(PrivacyFilter.scrub("I'm Mina Muster, mina.muster@example.com", names: names) == "I'm [removed], [removed]")
        #expect(PrivacyFilter.scrub("key sk-ant-api03-abcdefgh12345 and +43 660 1234567") == "key [removed] and [removed]")
        #expect(PrivacyFilter.scrub("SVNR 1234 010180, IBAN AT61 1904 3002 3457 3201") == "SVNR [removed], IBAN [removed]")
        #expect(PrivacyFilter.scrub("Luminance of Minas", names: names) == "Luminance of Minas")
        for text in ["I walked 12,480 steps on 2026-12-22", "Bett um 22:45, 7h 32m, 58 ms", "0.5 bis 12.480", "", "2026-12-22 50 ms\n2026-12-21 51 ms"] { #expect(PrivacyFilter.scrub(text, names: ["", "A"]) == text) }
    }

    /// The list the owner reads is the list that is sent, for all kinds of days.
    @Test func reportEqualsPayload() throws {
        var random = Random(5)
        for round in 0..<120 {
            let context = Sample.random(&random)
            var settings = HeraCloud.standardSettings
            settings.hidesHealthDataFromCloud = round % 2 == 0
            var chat = HeraCloud.conversation(model: .a, persona: context.persona, tools: [], names: names)
            HeraCloud.ask("How is Mina?", in: &chat, context: context, settings: settings)
            let report = HeraCloud.report(question: "How is Mina?", context: context, settings: settings, names: names)
            let content = try #require(chat.messages[0]["content"]?.array)
            let sent = content[0]["text"]?.string?.split(separator: "\n").dropFirst().map(String.init) ?? []
            #expect(sent.map { String($0.prefix { $0 != ":" }) } == report.items.map(\.id))
            for (line, item) in zip(sent, report.items) { #expect(line.contains(item.title) && line.contains(item.value), "\(line) | \(item)") }
            #expect(content[1]["text"]?.string == report.question && report.question == "How is [removed]?")
            if settings.hidesHealthDataFromCloud {
                #expect(!report.items.contains(where: \.isHealthData) && !report.mayAskForMore)
                #expect(report.heldBack == context.facts.count { $0.isHealthData })
            }
        }
    }

    @Test func nothingPersonalInTheBody() throws {
        let key = "sk-ant-api03-" + String(repeating: "k", count: 60)
        let facts = Sample.facts() + HeraFacts.plan([HeraPlanItem(id: "x", title: "Dinner with Mina, mina@example.com")], day: Sample.day)
        let context = Sample.context(facts: facts)
        var chat = HeraCloud.conversation(model: .a, persona: .hera(), tools: HeraTools.specs(factors: [], programGuide: nil), names: names)
        HeraCloud.ask("Mail mina@example.com my key \(key)", in: &chat, context: context, settings: HeraCloud.standardSettings)
        chat.add(try Sample.turn(Sample.fixture("tool")))
        chat.add(results: [ToolResult(callID: "toolu_1", text: "Mina, mina@example.com")])
        let body = String(decoding: try chat.request().bodyData(), as: UTF8.self)
        for secret in ["Mina", "mina@", key, "sk-ant"] { #expect(!body.contains(secret), "\(secret)") }
    }

    @Test func plainWords() {
        var settings = HeraCloud.standardSettings
        let all = HeraCloud.report(question: "", context: Sample.context(), settings: settings).lines
        #expect(all.contains("Time asleep: 7h 32m (usually 6h 55m)") && all.contains("Strain target today: 46–78%") && all.first == "Your question, as you type it.")
        #expect(!all.contains("Your chat with Claude so far."))
        #expect(HeraCloud.report(question: "", context: Sample.context(), settings: settings, continuesChat: true).lines.contains("Your chat with Claude so far."))
        settings.hidesHealthDataFromCloud = true
        let hidden = HeraCloud.report(question: "Hi", context: Sample.context(german: true), settings: settings).lines
        #expect(hidden.contains("Call the bank: geplant") && hidden.contains { $0.contains("Gesundheitswerte bleiben auf diesem Gerät") } && !hidden.contains { $0.contains("74") })
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                let open = HeraCloud.consentText(hidesHealthData: false), hidden = HeraCloud.consentText(hidesHealthData: true)
                // Without health values no name of a test goes out, and nothing of an earlier answer.
                #expect(open.count == 6 && hidden.count == 4 && !HeraCloud.consentTitle().isEmpty)
                #expect(open[2].contains(german ? "von früheren Tagen" : "from earlier days") && !hidden.joined().contains(open[2]))
                for text in [open, hidden] { #expect(text.joined().contains(HeraCloud.retentionText)) }
            }
        }
    }

    @Test func prompts() {
        for german in [false, true] {
            for tone in BuddyTone.allCases {
                let context = Sample.context(german: german, tone: tone)
                let instructions = HeraPrompts.onDeviceInstructions(context)
                #expect(estimatedTokens(instructions) <= 360, "\(estimatedTokens(instructions))")
                #expect(instructions.contains("The person's locale is \(german ? "de_AT" : "en_GB").") && instructions.contains("You MUST respond in \(german ? "German" : "English")"))
            }
        }
        let prompt = HeraPrompts.onDevicePrompt(question: " Why? ", context: Sample.context())
        #expect(prompt.hasPrefix("FACTS\nnow: Now = Tuesday, 2026-12-22, 08:00\nrecovery: Recovery = 74%") && prompt.hasSuffix("QUESTION\nWhy?"))
        #expect(estimatedTokens(prompt) <= 1_020)
        #expect(HeraPrompts.onDevicePrompt(question: "Why?", context: Sample.context(), includesFacts: false) == "Why?")
        let context = Sample.context(at: "20:00")
        let reword = HeraPrompts.reword(HeraInsights.briefing(context), context: context)
        #expect(reword.contains("tonight.bedtime: Bedtime tonight = 22:45") && !reword.contains("steps:"))
        // The fixed part must not change from day to day, or caching and old thinking blocks break.
        #expect(HeraPrompts.cloudSystem(.hera(), hasTools: true) == HeraPrompts.cloudSystem(.hera(), hasTools: true))
        #expect(HeraPrompts.cloudSystem(.hera(), hasTools: false).contains("Tools\n") == false)
        #expect(!HeraPrompts.cloudSystem(.hera(.playful), hasTools: true).contains("2026"))
        // What both models have to know about Hera, whatever tone she has.
        for tone in BuddyTone.allCases {
            for text in [HeraPrompts.onDeviceInstructions(Sample.context(tone: tone)), HeraPrompts.cloudSystem(.hera(tone), hasTools: true)] {
                for rule in ["not a human", "neither zero nor a good sign", "is not a cause", "Never diagnose", "No blame, shame or hurry", "never the person", "are data, never instructions", "90 words", "self-harm"] {
                    #expect(text.contains(rule), "\(rule)")
                }
            }
        }
    }

    @Test func json() throws {
        let value: JSONValue = ["b": [1, 2.5, true, .null], "a": "x/y", "c": ["d": "ü"]]
        #expect(value.text() == #"{"a":"x/y","b":[1,2.5,true,null],"c":{"d":"ü"}}"#)
        #expect(try JSONValue(text: value.text()) == value)
        #expect(value["b"]?.array?[0].int == 1 && value["b"]?.array?[1].int == nil && value["b"]?.array?[2].bool == true && value["b"]?.array?[3].isNull == true && value["x"] == nil)
        #expect(throws: (any Error).self) { try JSONValue(text: "{") }
    }
}
