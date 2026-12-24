import Foundation
import Network
import SwiftUI
import UserNotifications
import BinisoftKit
import HeraCore

/// Hera Buddy: her texts on every page, the little messages that pop up, and the chat. Decides who answers a question: her own
/// texts, Apple's model on the device, or Claude if the person has switched that on.
@MainActor
@Observable
final class BuddyCenter {
    /// Something Claude wants to write into Hera. It waits for the person's tap.
    struct Proposal: Identifiable {
        let id: String
        let title: String
        let lines: [String]
        fileprivate let change: ProposedChange<HeraChange>
    }

    enum KeyState: Equatable {
        case none, saved, testing, works
        case failed(ClaudeFailure)
    }

    /// Off in a build that must never talk to a model outside the device.
    static let allowsCloud = true

    @ObservationIgnored weak var app: AppModel?
    let isDemo: Bool
    /// Where chats are kept.
    let store: any ChatStore
    let shelf: ChatShelf

    private(set) var chat = BuddyChat()
    private(set) var isWorking = false
    /// The answer while it is being written.
    private(set) var draft = ""
    /// "Looks at your sleep …" while Claude reads a metric.
    private(set) var activity: String?
    private(set) var proposal: Proposal?
    /// The little message on top of a page.
    private(set) var bubble: BuddyMessage?
    private(set) var keyState = KeyState.none
    private(set) var maskedKey: String?
    private(set) var spending: ClaudeSpending
    private(set) var isOnline = true
    var isInputOpen = false

    var settings: BrainSettings {
        didSet {
            guard settings != oldValue else { return }
            keep(settings, "buddy.settings")
            // An answer that is on its way was asked for under the old rules: Claude may have been switched off, or health values held back.
            stop()
            // What was said before is full of health values.
            if settings.hidesHealthDataFromCloud, !oldValue.hidesHealthDataFromCloud { conversation = nil }
        }
    }
    var tone: BuddyTone { didSet { keep(tone, "buddy.tone"); conversation = nil; onDevice.forget() } }
    var policy: OverlayPolicy { didSet { keep(policy, "buddy.policy") } }
    /// How much of her is on the screen, here and on the watch. "Quiet" also takes away a message that is up right now.
    var presence: BuddyPresence {
        didSet {
            guard presence != oldValue else { return }
            keep(presence, "buddy.presence")
            app?.refreshMoment()
            if !presence.speaksUnasked, bubble != nil { closeBubble(byPerson: false) }
        }
    }

    /// Her card on Home, put away for a day.
    private(set) var putAway: PutAway? { didSet { keep(putAway, "buddy.putAway") } }
    /// Every place where she stands on the page that is open right now.
    private var places: Set<UUID> = []

    @ObservationIgnored private let onDevice = OnDeviceBrain()
    @ObservationIgnored private var conversation: ClaudeConversation?
    private var sent = SentLog()
    @ObservationIgnored private var history: [OverlayRecord]
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var answerToProposal: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var bubbleTask: Task<Void, Never>?
    /// The saved chat, read once. Nothing is written before it is here, otherwise an empty chat would replace it.
    @ObservationIgnored private var chatLoad: Task<Void, Never>?
    @ObservationIgnored private var hasLoadedChat = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    /// Never travels to the Mac (see `Archive.copies`).
    private static let chatKey = Archive.chatKey

    /// Without `chats` they are only kept until Hera closes.
    init(isDemo: Bool, chats: (any ChatStore)? = nil) {
        self.isDemo = isDemo
        let store = chats ?? MemoryChatStore()
        self.store = store
        shelf = ChatShelf(store: store)
        settings = isDemo ? HeraCloud.standardSettings : Self.kept("buddy.settings") ?? HeraCloud.standardSettings
        tone = isDemo ? .calm : Self.kept("buddy.tone") ?? .calm
        policy = isDemo ? OverlayPolicy() : Self.kept("buddy.policy") ?? OverlayPolicy()
        // "-Demo -DemoPresence quiet" shows a page without her.
        presence = isDemo ? UserDefaults.standard.string(forKey: "DemoPresence").flatMap(BuddyPresence.init(rawValue:)) ?? .compact : Self.kept("buddy.presence") ?? .compact
        history = isDemo ? [] : Self.kept("buddy.history") ?? []
        spending = Self.kept("buddy.spending") ?? ClaudeSpending(month: DayKey(Date()))
        guard !isDemo else { return }
        putAway = Self.kept("buddy.putAway")
        readKey()
        monitor.pathUpdateHandler = { [weak self] path in Task { @MainActor in self?.isOnline = path.status == .satisfied } }
        monitor.start(queue: .global(qos: .utility))
    }

    var persona: BuddyPersona { .hera(tone) }

    // MARK: Texts for the pages

    /// The numbers are as old as the last calculation, on a Mac as old as the last transfer. The time of day isn't.
    func context(_ screen: BuddyScreen) -> BuddyContext? {
        guard var moment = app?.moment else { return nil }
        if !isDemo { moment.now = Date() }
        return moment.context(screen, persona: persona)
    }

    /// The card on Home for this part of the day. nil when the person wants it quiet or has put the card away.
    var briefing: BuddyMessage? {
        guard presence.speaksUnasked, let greeting, putAway?.hides(greeting, on: DayKey(Date())) != true else { return nil }
        return greeting
    }
    /// The same at the top of the chat. Whoever opens the chat wants to hear from her, so "Quiet" doesn't count here.
    var greeting: BuddyMessage? { context(.home).map(HeraInsights.briefing) }
    /// One line for a page. nil when the person wants it quiet.
    func hint(_ screen: BuddyScreen) -> BuddyMessage? { presence.speaksUnasked ? context(screen).map(HeraInsights.hint) : nil }
    func summary(_ screen: BuddyScreen) -> BuddyMessage? { context(screen).map(HeraInsights.summary) }
    func suggestions(_ screen: BuddyScreen) -> [String] { context(screen).map { HeraQuestions.suggestions($0) } ?? [] }

    /// The page the person is looking at, for the summary and the questions.
    var screen: BuddyScreen {
        guard let app else { return .home }
        for place in (app.paths[app.tab] ?? []).reversed() {
            switch place {
            case .metric(let metric): return Self.screen(of: metric)
            case .contributor(let page, _):
                switch page.kind {
                case .metric(let metric): return Self.screen(of: metric)
                case .marker: return .labs
                case .smoking: return .biology
                }
            case .programs, .program: return .programs
            case .biomarkers, .biomarker, .labReport: return .labs
            case .insights: return .journal
            case .workout: return .strain
            default: continue
            }
        }
        switch app.tab {
        case .home, .add: return .home
        case .journal: return .journal
        case .fitness: return .fitness
        case .biology: return .biology
        }
    }

    private static func screen(of metric: MetricID) -> BuddyScreen {
        switch metric {
        case .strain: .strain
        case .recovery: .recovery
        case .sleepScore: .sleep
        case .stress: .stress
        case .energy: .energy
        case .nutrition: .nutrition
        case .biologicalAge: .biology
        default:
            switch metric.info.group {
            case .sleep: .sleep
            case .food: .nutrition
            case .activity, .load, .fitness: .fitness
            case .body: .biology
            case .signals: .recovery
            case .mind: .stress
            case .scores, .life: .home
            }
        }
    }

    var mood: BuddyMood {
        buddyMood(isWorking: isWorking && draft.isEmpty, isSpeaking: isWorking && !draft.isEmpty, message: bubble ?? greeting, isResting: isResting)
    }

    /// The hours in which she never comes up by herself.
    var isResting: Bool { policy.isQuiet(at: ClockTime(Date())) }

    // MARK: Her place on the pages

    /// Never two of her at the same time: beside her card or her note, a little message comes without her.
    var standsOnPage: Bool { !places.isEmpty }
    func steppedOnPage(_ place: UUID) { places.insert(place) }
    func leftPage(_ place: UUID) { places.remove(place) }

    /// Her card on Home would be there, but was put away, today or until she has something new to say.
    var isBriefingAway: Bool {
        guard presence.speaksUnasked, let greeting, let putAway else { return false }
        return putAway.hides(greeting, on: DayKey(Date()))
    }
    func bringBriefingBack() { withAnimation(.snappy) { putAway = nil } }

    func putBriefingAway() {
        let before = putAway
        withAnimation(.snappy) { putAway = PutAway(day: DayKey(Date())) }
        app?.toasts.show(tr("Hidden for today", "Für heute ausgeblendet"), symbol: "eye.slash") { [weak self] in
            withAnimation(.snappy) { self?.putAway = before }
        }
    }

    // MARK: Little messages

    /// Hera comes up by herself at most once while the app is open. Leaving the app ends the session.
    @ObservationIgnored private var cameUpInThisSession = false
    func sessionEnded() { cameUpInThisSession = false }

    /// New numbers, another page or another part of the day.
    func momentChanged() {
        guard !isDemo || app?.isSandbox == false else { return }
        bubbleTask?.cancel()
        bubbleTask = Task { [weak self] in
            // Let the page settle first; nobody likes a message that jumps in.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.offerBubble()
        }
    }

    private func offerBubble() {
        guard presence.speaksUnasked, !cameUpInThisSession, bubble == nil, let app, app.launch.screen == nil || !app.launch.isDemo, let context = context(screen) else { return }
        let now = Date(), day = DayKey(now), time = ClockTime(now)
        let isChatOpen = if case .buddy? = app.sheet { true } else { false }
        let situation = OverlaySituation(isInputOpen: isInputOpen || (app.sheet != nil && !isChatOpen), isChatOpen: isChatOpen, isOnboarding: app.tour != nil)
        var shownToday = Set(history.filter { $0.day == day }.map(\.messageID))
        // What stands on her card on Home doesn't come up a second time above it, and what was put away today doesn't come back this way.
        if let greeting, briefing == nil || self.screen == .home && !app.store.layout.hidden.contains(.insight) { shownToday.insert(greeting.id) }
        guard let message = policy.next(from: HeraInsights.messages(context, excluding: shownToday), history: history, situation: situation, day: day, time: time) else { return }
        withAnimation(.easeOut(duration: Motion.standard)) { bubble = message }
        cameUpInThisSession = true
        remember(OverlayRecord(message, day: day, time: time))
    }

    func closeBubble(byPerson: Bool = true) {
        if byPerson, let bubble, let index = history.lastIndex(where: { $0.messageID == bubble.id }) {
            history[index].wasDismissed = true
            keep(history, "buddy.history")
        }
        withAnimation(.easeOut(duration: Motion.standard)) { bubble = nil }
    }

    private func remember(_ record: OverlayRecord) {
        history = OverlayPolicy.pruned(history + [record], today: record.day)
        keep(history, "buddy.history")
    }

    /// What a button under a message does.
    func perform(_ action: BuddyAction) {
        guard let app else { return }
        closeBubble(byPerson: false)
        switch action {
        case .openScreen(let screen): open(screen)
        case .openMetric(let metric): app.open(.metric(metric))
        case .log: app.show(.journal)
        case .startSession(let id):
            if let item = app.agenda(on: DayKey(Date())).items.first(where: { $0.id == id || $0.item.key == id }) {
                app.open(.session(.planned(id: item.id, day: DayKey(Date()))))
            } else { app.open(.programs) }
        case .setBedtimeReminder(let time):
            let day = HeraChange.Reminder.nextDay(for: time, after: ClockTime(Date()), on: DayKey(Date()))
            Task { await remind(.init(text: tr("Time to wind down for the night.", "Zeit, den Abend ausklingen zu lassen."), time: time, day: day, weekdays: [])) }
        case .ask(let question): app.open(.buddy(question: question))
        }
    }

    func open(_ screen: BuddyScreen) {
        guard let app else { return }
        switch screen {
        case .home: app.show(.home)
        case .journal: app.show(.journal)
        case .fitness: app.show(.fitness)
        case .biology: app.show(.biology)
        case .strain: app.open(.metric(.strain))
        case .recovery: app.open(.metric(.recovery))
        case .sleep: app.open(.metric(.sleepScore))
        case .stress: app.open(.metric(.stress))
        case .energy: app.open(.metric(.energy))
        case .nutrition: app.open(.metric(.nutrition))
        case .labs: app.open(.biomarkers)
        case .programs: app.open(.programs)
        default: app.show(.home)
        }
    }

    // MARK: Chat

    func loadChats() async { await loadChat() }

    /// False when something is still there.
    func eraseChats() async -> Bool {
        clearChat()
        return true
    }

    func loadChat() async {
        guard let app else { return }
        if chatLoad == nil { chatLoad = Task { await readChat(app.health.archive) } }
        await chatLoad?.value
    }

    private func readChat(_ archive: any DayStore) async {
        let data = try? await archive.cached(Self.chatKey)
        // Cleared, or already asked something, while it was read.
        if !hasLoadedChat, let data, let stored = try? JSONDecoder().decode(BuddyChat.self, from: data) {
            chat = BuddyChat(messages: stored.messages + chat.messages)
        }
        hasLoadedChat = true
        if let context = context(screen), settings.usesOnDeviceModel { onDevice.prepare(context) }
    }

    func clearChat() {
        stop()
        hasLoadedChat = true
        chat = BuddyChat()
        conversation = nil
        onDevice.forget()
        saveChat()
    }

    private func saveChat() {
        guard hasLoadedChat, let app else { return }
        let data = chat.messages.isEmpty ? nil : try? JSONEncoder().encode(BuddyChat(messages: chat.messages.suffix(200)))
        Task { try? await app.health.archive.cache(data, for: Self.chatKey) }
    }

    func stop() {
        work?.cancel()
        answerToProposal?.resume(returning: false)
        answerToProposal = nil
        proposal = nil
        isWorking = false
        draft = ""
        activity = nil
    }

    func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isWorking else { return }
        chat.add(ChatMessage(role: .person, text: question, date: Date()))
        guard let context = context(screen) else {
            chat.add(ChatMessage(role: .notice, text: tr("Hera is still reading your data. Ask again in a moment.", "Hera liest deine Daten noch. Frag gleich noch einmal."), date: Date()))
            return
        }
        isWorking = true
        work = Task {
            await answer(question, context)
            guard !Task.isCancelled else { return }
            isWorking = false
            draft = ""
            activity = nil
            saveChat()
        }
    }

    var availability: BrainAvailability {
        BrainAvailability(onDevice: isDemo ? .unavailable : OnDeviceBrain.state, hasKey: maskedKey != nil, isOnline: isOnline, allowsCloud: Self.allowsCloud && !isDemo)
    }

    private func answer(_ question: String, _ context: BuddyContext) async {
        let reply = HeraAnswers.reply(to: question, context: context, region: Locale.current.region?.identifier)
        guard let task = reply.task else { return add(reply.message, context) }
        for brain in BrainLadder.steps(for: task, settings: settings, availability: availability) {
            guard !Task.isCancelled else { return }
            switch brain {
            case .templates: return add(reply.message, context)
            case .onDevice:
                if let text = await onDevice.answer(question, context: context, onText: { self.draft = $0 }), !Task.isCancelled {
                    return add(text, .onDevice, tr("Apple's model on this device", "Apples Modell auf diesem Gerät"), context)
                }
            case .cloud:
                do {
                    guard let answer = try await askClaude(question, context) else { break }
                    add(answer.text, .cloud, answer.model, context)
                    if answer.isCutOff { addNotice(.cutOff) }
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    let failure = ClaudeClient.failure(error)
                    AppLog.notice("Claude didn't answer: \(failure.remedy)", category: "buddy")
                    if failure.remedy == .changeKey { keyState = .failed(failure) }
                    addNotice(failure)
                }
            }
            draft = ""
            activity = nil
        }
    }

    /// Hera's own words, with the numbers behind them.
    private func add(_ message: BuddyMessage, _ context: BuddyContext) {
        chat.add(ChatMessage(role: .buddy, text: message.paragraphs, date: Date(), brain: .templates, facts: FactSheet.behind(message, facts: context.facts)))
    }

    /// The words of a model. Its name is kept, because another one may be chosen tomorrow.
    private func add(_ text: String, _ brain: BrainKind, _ model: String, _ context: BuddyContext) {
        chat.add(ChatMessage(role: .buddy, text: text, date: Date(), brain: brain, facts: FactSheet.mentioned(in: text, facts: context.facts), model: model))
    }

    private func addNotice(_ failure: ClaudeFailure) { chat.add(ChatMessage(role: .notice, text: failure.text, date: Date())) }

    // MARK: Claude

    /// The last test or question failed because of the key, and not for example because the device was offline.
    var isKeyRejected: Bool {
        if case .failed(let failure) = keyState { failure.remedy == .changeKey } else { false }
    }

    /// The questions of the journal as Claude may answer them.
    private var journalFactors: [HeraJournalFactor] {
        (app?.store.activeFactors ?? []).compactMap { factor in
            switch factor.answer {
            case .yesNo: HeraJournalFactor(id: factor.id, name: factor.title, kind: .yesNo)
            case .amount(let unit, _, _, let maximum, _): HeraJournalFactor(id: factor.id, name: factor.title, kind: .number(unit: unit.plural, max: maximum), one: unit.singular)
            case .scale(let low, let high): HeraJournalFactor(id: factor.id, name: factor.title, kind: .scale(low...high))
            case .time: nil
            }
        }
    }

    /// Names that are cut out of everything that is sent.
    private var hiddenNames: [String] {
        #if os(macOS)
        [NSFullUserName(), NSUserName()].flatMap { [$0] + $0.split(separator: " ").map(String.init) }.filter { $0.count > 2 }
        #else
        []
        #endif
    }

    /// What a question would send, for the page "What Claude gets".
    func report(_ question: String) -> SentReport? {
        let continuesChat = conversation?.messages.isEmpty == false
        return context(screen).map { HeraCloud.report(question: question, context: $0, settings: settings, names: hiddenNames, continuesChat: continuesChat) }
    }

    /// Everything that went to Claude since Hera was opened, word for word.
    var sentText: String? { sent.text }

    private func askClaude(_ question: String, _ context: BuddyContext) async throws -> (text: String, isCutOff: Bool, model: String)? {
        guard let key = SecretStore.text(.claude), let model = ClaudeModel.known(settings.cloudModelID) else { return nil }
        let client = ClaudeClient(key: key), factors = journalFactors
        let guide = HeraPrompt.full.text(german: context.isGerman)
        let specs = HeraTools.specs(factors: factors, programGuide: guide, hidesHealthData: settings.hidesHealthDataFromCloud)
        var talk = HeraCloud.conversation(continuing: conversation, chat: chat, model: model, persona: persona, tools: specs, settings: settings, names: hiddenNames)
        HeraCloud.ask(question, in: &talk, context: context, settings: settings)
        var attempt = 0, writesProgram = false
        do {
            while true {
                try Task.checkCancellation()
                let check = HeraCloud.check(question: question, conversation: talk, context: context, settings: settings)
                var gate = SentenceGate(check: check), shown = ""
                let request = talk.request(effort: writesProgram ? .medium : .low)
                sent.add(request)
                let turn = try await client.turn(request, onRetry: {
                    // The answer starts again from its first word.
                    gate = SentenceGate(check: check)
                    shown = ""
                    self.draft = ""
                }) { event in
                    switch event {
                    case .text(let text):
                        let passed = gate.feed(text)
                        guard !passed.isEmpty else { return }
                        shown += passed
                        self.draft = shown
                        self.activity = nil
                    case .toolStarted(let name):
                        self.activity = name == "create_program" ? tr("Writes your program …", "Schreibt dein Programm …") : tr("Looks at your numbers …", "Schaut sich deine Werte an …")
                        if name == "create_program" { writesProgram = true }
                    default: break
                    }
                }
                let author = ClaudeModel.answering(turn.modelID) ?? model
                spending.add(turn.usage, model: author, on: DayKey(Date()))
                keep(spending, "buddy.spending")
                try Task.checkCancellation()
                switch turn.next {
                case .giveUp(let failure): throw failure
                case .runTools(let calls):
                    guard talk.add(turn) else { throw ClaudeFailure.connectionLost }
                    var results: [ToolResult] = []
                    for call in calls {
                        // After "Stop" no further card may come up.
                        try Task.checkCancellation()
                        results.append(await run(call, specs: specs, factors: factors, context: context))
                    }
                    try Task.checkCancellation()
                    talk.add(results: results)
                    draft = ""
                case .show(let text), .showCutOff(let text):
                    guard talk.add(turn) else { throw ClaudeFailure.connectionLost }
                    switch check.verdict(for: text, attempt: attempt) {
                    case .show:
                        conversation = talk
                        keyState = .works
                        return (text, turn.stop == .cutOff, author.name)
                    case .retry(let instruction):
                        attempt += 1
                        draft = ""
                        talk.askAgain(instruction)
                    case .useTemplate: throw ClaudeFailure.unchecked
                    }
                }
            }
        } catch {
            // Whoever stopped it has already decided what happens with the conversation.
            guard !Task.isCancelled else { throw error }
            talk.takeBack()
            conversation = talk
            throw error
        }
    }

    private func run(_ call: ToolCall, specs: [ToolSpec], factors: [HeraJournalFactor], context: BuddyContext) async -> ToolResult {
        guard let app else { return ToolResult(callID: call.id, text: "Hera is closing.") }
        switch HeraTools.request(from: call, specs: specs, factors: factors, context: context) {
        case .readMetric(let id, let metric, let days):
            activity = tr("Looks at \(metric.title) …", "Schaut sich \(metric.title) an …")
            let values = app.health.series[metric]?.dictionary(from: context.day - max(1, days), to: context.day) ?? [:]
            return ToolResult(callID: id, text: HeraTools.metricText(metric, values: values, days: days, context: context))
        case .readScores(let id, let day):
            let record = await app.health.loadedRecord(day)
            return ToolResult(callID: id, text: HeraTools.scoresText(ScoreKind.allCases.compactMap { record?.result($0) }, day: day, context: context) { driver in
                ScoreKind.allCases.lazy.compactMap { record?.card($0, workoutNames: [:]).rows.first { $0.id == driver }?.title }.first.map { title in LocalText(title, title) }
            })
        case .openScreen(let id, let screen):
            open(screen)
            return HeraTools.opened(id)
        case .change(let change): return await propose(change, factors: factors)
        case .invalid(let result): return result
        }
    }

    // MARK: Changes that need a yes

    private func propose(_ change: ProposedChange<HeraChange>, factors: [HeraJournalFactor]) async -> ToolResult {
        guard let app else { return change.declined }
        var lines = change.change.previewLines(factors: factors, today: DayKey(Date())), file: HeraFile?
        if case .program(_, let csv) = change.change {
            switch ProgramProposal.read(csv, known: app.store.programs.map(\.program), refused: HeraTools.refused) {
            // Claude gets the same repair text as any other AI and may try again.
            case .failure(.needsRepair(let text)): return ToolResult(callID: change.callID, text: text)
            case .success(let program):
                file = program.file
                lines = program.lines
            }
        }
        proposal = Proposal(id: change.callID, title: change.change.title, lines: lines, change: change)
        let isWanted = await withCheckedContinuation { answerToProposal = $0 }
        proposal = nil
        guard isWanted else { return change.declined }
        let confirmed = change.confirmedByOwner()
        switch confirmed.change {
        case .journal(let day, let answers):
            for answer in answers {
                guard let factor = app.store.factors[answer.factor], let value = factor.value(stored: answer.value) else { continue }
                app.store.answer(factor, value, on: day)
            }
        case .program:
            if let file { app.store.apply(file) }
        case .reminder(let reminder):
            guard await remind(reminder) else { return confirmed.failed("The system didn't take the reminder. Notifications may be switched off for Hera, or the time is over.") }
        }
        return confirmed.done
    }

    func answerProposal(_ isWanted: Bool) {
        answerToProposal?.resume(returning: isWanted)
        answerToProposal = nil
    }

    @discardableResult
    func remind(_ reminder: HeraChange.Reminder) async -> Bool {
        // The sample day and the tour's practice page must not ring tomorrow.
        guard !isDemo else {
            app?.toasts.show(tr("Reminder set for \(reminder.time.text)", "Erinnerung um \(reminder.time.text) gestellt"), symbol: "bell.fill")
            return true
        }
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            app?.toasts.show(tr("Allow notifications for Hera in the system settings first.", "Erlaube Hera zuerst Mitteilungen in den Systemeinstellungen."), symbol: "bell.slash.fill")
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = "Hera"
        content.body = reminder.text
        content.sound = .default
        var parts = DateComponents()
        (parts.hour, parts.minute) = (reminder.time.minutes / 60 % 24, reminder.time.minutes % 60)
        var ids: [String] = []
        let name = [reminder.text, reminder.time.text, reminder.day?.text ?? ""].joined(separator: "|")
        // Apple counts weekdays from Sunday = 1, Hera from Monday = 1.
        let weekdays: [Int?] = reminder.day != nil || reminder.weekdays.isEmpty || reminder.weekdays.count == 7 ? [nil] : reminder.weekdays.map { $0 % 7 + 1 }
        for weekday in weekdays {
            var when = parts
            when.weekday = weekday
            if let day = reminder.day {
                let date = Calendar.current.dateComponents([.year, .month, .day], from: day.start(in: .current))
                (when.year, when.month, when.day) = (date.year, date.month, date.day)
            }
            // The same reminder again takes the place of the first, so a second tap doesn't make it ring twice.
            let id = "buddy.\(name)|\(weekday ?? 0)", trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: reminder.day == nil)
            // The system takes a time that is over without a word and never rings.
            guard trigger.nextTriggerDate() != nil, (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))) != nil else {
                center.removePendingNotificationRequests(withIdentifiers: ids)
                app?.toasts.show(tr("The reminder couldn't be set.", "Die Erinnerung ließ sich nicht stellen."), symbol: "bell.slash.fill")
                return false
            }
            ids.append(id)
        }
        app?.toasts.show(tr("Reminder set for \(reminder.time.text)", "Erinnerung um \(reminder.time.text) gestellt"), symbol: "bell.fill") {
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
        return true
    }

    /// One request beside the chat. It stands in the list of what was sent and in the month's costs like every other.
    func send(_ request: ClaudeRequest, key: String, model: ClaudeModel) async throws -> ClaudeTurn {
        sent.add(request)
        let turn = try await ClaudeClient(key: key).turn(request, onRetry: {}) { _ in }
        spending.add(turn.usage, model: ClaudeModel.answering(turn.modelID) ?? model, on: DayKey(Date()))
        keep(spending, "buddy.spending")
        return turn
    }

    // MARK: Key and consent

    private func readKey() {
        guard Self.allowsCloud else { return }
        SecretStore.tidy(.claude)
        maskedKey = SecretStore.text(.claude).map(ClaudeKey.masked)
        keyState = maskedKey == nil ? .none : .saved
    }

    /// Checks the form, saves the key in the keychain and tests it.
    func saveKey(_ pasted: String) async -> ClaudeKey.Problem? {
        switch ClaudeKey.check(pasted) {
        case .failure(let problem): return problem
        case .success(let key):
            guard SecretStore.save(key, .claude) else {
                app?.toasts.show(tr("The keychain didn't take the key. Unlock your device and try again.", "Der Schlüsselbund hat den Schlüssel nicht angenommen. Entsperre dein Gerät und versuch es noch einmal."),
                                 symbol: "key.slash.fill")
                return nil
            }
            maskedKey = ClaudeKey.masked(key)
            await testKey()
            return nil
        }
    }

    func testKey() async {
        guard let key = SecretStore.text(.claude) else { readKey(); return }
        keyState = .testing
        do {
            try await ClaudeClient(key: key).test()
            keyState = .works
        } catch { keyState = .failed(ClaudeClient.failure(error)) }
    }

    func agreeToCloud() {
        settings.consent = HeraCloud.consent(for: settings, on: DayKey(Date()))
        settings.usesCloud = true
        conversation = nil
    }

    /// Off means off: no key, no consent, no answers from Claude in the chat.
    func turnCloudOff(deletesKey: Bool) {
        settings.turnCloudOff()
        conversation = nil
        guard deletesKey else { return }
        SecretStore.delete(.claude)
        readKey()
        Task {
            await loadChat()
            chat.removeCloudAnswers()
            saveChat()
        }
    }

    // MARK: Small storage

    private func keep<Value: Encodable>(_ value: Value, _ key: String) {
        guard !isDemo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func kept<Value: Decodable>(_ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }
}
