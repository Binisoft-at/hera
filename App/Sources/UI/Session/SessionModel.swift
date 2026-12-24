import Foundation
import Observation
import BinisoftKit
import HeraCore
#if os(iOS)
import HealthKit
#endif

/// Runs one session: the clock, the voice, the sounds and what was counted. The page only shows it.
@MainActor
@Observable
final class SessionModel {
    enum Page { case intro, running, finished }

    enum VoiceState: Equatable {
        case silent, device, ready
        case asks(SpeechCost)
        case loading(Double)
        case failed(SpeechProblem)
    }

    enum Outcome { case done, partly, tooLittle }

    let item: ProgramItem
    let program: Program?
    /// nil = an own session or one from a program that isn't running.
    let planned: PlannedItem?
    let day: DayKey
    let guide: AudioGuide
    let earlier: [DoneMark]
    let voices: VoiceCenter

    private(set) var page = Page.intro
    private(set) var run: SessionRun
    /// Closed in the middle earlier today.
    private(set) var open: SessionRun?
    /// Moves ten times a second while the session runs.
    private(set) var now = Date()
    /// The voice breathes along inside of a spoken text.
    private(set) var isBreathingInside = false
    /// The sentence that is being said.
    private(set) var caption: String?
    private(set) var voiceState = VoiceState.silent
    private(set) var outcome = Outcome.done
    /// This part of the plan was done to the end before; ending early now takes nothing away.
    private(set) var wasDone = false
    private(set) var savedMindful = false
    private(set) var isStarting = false
    /// Counts up, for the haptics.
    private(set) var stepChanges = 0
    private(set) var breathChanges = 0
    var background: BackgroundSound { didSet { if background != oldValue { backgroundChanged() } } }

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var cursor: GuideCursor?
    /// Where the guide stopped in `open`.
    @ObservationIgnored private var openPlace: GuideCursor.Place?
    @ObservationIgnored private var isAdjusted = false
    @ObservationIgnored private var lastSecond = 0
    @ObservationIgnored private var slot = 0
    @ObservationIgnored private var mixesWithMusic = false
    @ObservationIgnored private var isQuiet = false
    @ObservationIgnored private var wasInterrupted = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var purchase: Task<Void, Never>?
    @ObservationIgnored private var previewing: Task<Void, Never>?
    @ObservationIgnored private let sound = SessionSound()
    @ObservationIgnored private let voice: SessionVoice
    @ObservationIgnored private let remote = SessionRemote()

    init(app: AppModel, item: ProgramItem, program: Program?, planned: PlannedItem?, day: DayKey) {
        self.app = app
        self.item = item
        self.program = program
        self.planned = planned
        self.day = day
        let voices = VoiceCenter.shared
        self.voices = voices
        voice = SessionVoice(center: voices)
        let guide = AudioGuide(item: item, program: program)
        self.guide = guide
        run = SessionRun(item: item, style: program?.guide.style, language: guide.language)
        background = voices.settings.sounds[item.key] ?? guide.sound
        let finished = app.store.finishedSessions(item, program: planned?.program)
        earlier = finished
        slot = DoneMark.freeSlot(on: day, in: finished)
        if !app.isSandbox, !app.launch.isDemo, let shelf = SessionShelf.open(named: name, item: item) { (open, openPlace) = (shelf.run, shelf.place) }
    }

    /// Finds the session again on the shelf.
    private var name: String { planned.map { "\($0.program)|\($0.item.key)|\($0.day.text)|\($0.slot)" } ?? "own|\(item.key)" }
    private var isPrivate: Bool { app?.isSandbox != false || app?.launch.isDemo != false }

    // MARK: What the page shows

    var step: RunStep? { run.current }
    var isPaused: Bool { run.phase == .paused }
    var isActive: Bool { page == .running }
    var elapsed: Double { run.elapsed(now) }
    var remaining: Double? { run.remaining(now) }
    /// Begins with the number that is planned.
    var count: Int { step.flatMap { run.counts[$0.answerKey] ?? $0.step.count } ?? 0 }
    var answer: String? { step.flatMap { run.answers[$0.answerKey] } }
    var value: Double? { step.flatMap { run.values[$0.answerKey] } }

    /// Exact to the frame, for the animation. nil while there is nothing to breathe along.
    func breath(at date: Date) -> BreathPattern.Moment? { cursor?.breath(at: run.elapsed(date)) }

    /// What was done in this step last time.
    var lastAnswer: String? { step.flatMap { step in earlier.first { $0.answers[step.answerKey] != nil }?.answers[step.answerKey] } }

    func lastValue(_ metric: MetricID) -> Double? { app?.health[metric].latest(on: DayKey(Date()))?.value }

    // MARK: Voice

    /// Looks what the guide needs. Short ones are bought at once, long ones ask.
    func prepareVoice() async {
        await voices.loadInstalled()
        guard page == .intro else { return }
        if case .loading = voiceState { return }
        switch voices.plan(for: guide) {
        case .silent: voiceState = .silent
        case .device: voiceState = .device
        case .ready: voiceState = .ready
        case .missing(let cost):
            if isPrivate { voiceState = .device } else if cost.needsQuestion { voiceState = .asks(cost) } else { buyVoice() }
        }
        if case .asks = voiceState, voices.account == nil { await voices.loadAccount() }
    }

    func buyVoice() {
        purchase?.cancel()
        voiceState = .loading(0)
        purchase = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.voices.buy(self.voices.requests(for: self.guide)) { [weak self] share in
                    if case .loading? = self?.voiceState { self?.voiceState = .loading(share) }
                }
                self.voiceState = .ready
            } catch is CancellationError {
                return
            } catch { self.voiceState = .failed(SpeechProblem.from(error)) }
        }
    }

    func useDeviceVoice() {
        purchase?.cancel()
        voiceState = .device
    }

    // MARK: Sound

    private func backgroundChanged() {
        voices.settings.sounds[item.key] = background == guide.sound ? nil : background
        if page == .running { sound.play(background) } else if page == .intro { preview() }
    }

    /// A few seconds to choose by ear.
    private func preview() {
        previewing?.cancel()
        guard background != .silence else { sound.stop(); SessionSpeaker.deactivate(for: self); return }
        SessionSpeaker.activate(keepsMusic: true, for: self)
        sound.volume = Float(voices.settings.soundVolume)
        previewing = Task {
            await sound.start(background)
            // Another sound was tapped, or the session itself has begun.
            guard !Task.isCancelled else { return }
            sound.stop(after: 7)
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { SessionSpeaker.deactivate(for: self) }
        }
    }

    func volumesChanged() { sound.volume = Float(voices.settings.soundVolume) }

    // MARK: Control

    func start(goesOn: Bool = false) {
        guard page == .intro, !isStarting else { return }
        isStarting = true
        previewing?.cancel()
        // The bought voice only when it is complete: two voices in one session sound broken.
        voice.files = voiceState == .ready ? voices.boughtFiles(for: guide) : [:]
        if case .loading = voiceState { useDeviceVoice() }
        mixesWithMusic = voices.settings.keepsMusic && SessionSpeaker.isMusicPlaying
        SessionSpeaker.activate(keepsMusic: mixesWithMusic, for: self)
        sound.volume = Float(voices.settings.soundVolume)
        Task {
            await sound.start(background)
            begin(goesOn: goesOn)
        }
    }

    private func begin(goesOn: Bool) {
        // Closed while the sounds were being prepared.
        guard page == .intro, isStarting else { sound.stop(); SessionSpeaker.deactivate(for: self); return }
        isStarting = false
        now = Date()
        let place = goesOn ? openPlace : nil
        if goesOn, let open { run = open }
        open = nil
        openPlace = nil
        page = .running
        if run.phase == .paused { run.resume(now) } else { _ = run.start(now) }
        guard run.phase == .running else { finish(isNatural: true); return }
        remote.activate(SessionRemote.Actions(
            play: { [weak self] in self?.resume() }, pause: { [weak self] in self?.pause() }, toggle: { [weak self] in self?.togglePause() },
            next: { [weak self] in self?.next() }, previous: { [weak self] in self?.previous() },
            interrupted: { [weak self] in self?.interrupted($0) }, headphonesRemoved: { [weak self] in self?.pause() }))
        SessionRemote.keepScreenOn(true)
        enter(isNatural: true, at: place)
        runClock()
    }

    private func runClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.tick() != nil else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func togglePause() { isPaused ? resume() : pause() }

    func pause() {
        guard page == .running, run.phase == .running else { return }
        now = Date()
        run.pause(now)
        voice.pause()
        sound.pause()
        clock?.cancel()
        // The music of another app is only turned down as long as Hera has the speaker.
        if mixesWithMusic {
            isQuiet = false
            // A call has taken the speaker already, and Hera wants to know when it is over.
            if !wasInterrupted { SessionSpeaker.deactivate(for: self) }
        }
        SessionRemote.keepScreenOn(false)
        shelve()
        publish()
    }

    func resume() {
        guard page == .running, run.phase == .paused else { return }
        wasInterrupted = false
        now = Date()
        run.resume(now)
        SessionSpeaker.activate(keepsMusic: mixesWithMusic, for: self)
        sound.resume()
        voice.resume()
        SessionRemote.keepScreenOn(true)
        runClock()
        publish()
    }

    private func interrupted(_ began: Bool) {
        if began {
            wasInterrupted = run.phase == .running
            pause()
        } else if wasInterrupted { resume() }
    }

    func next() {
        // Nobody changed the number, so it was done as planned.
        if page == .running, let step, step.step.kind == .count, run.counts[step.answerKey] == nil { addCount(0) }
        move { $0.next($1) }
    }

    func previous() { move { $0.previous($1) } }

    private func move(_ change: (inout SessionRun, Date) -> [SessionEvent]) {
        guard page == .running else { return }
        let wasPaused = isPaused
        now = Date()
        let events = change(&run, now)
        guard !events.isEmpty else { return }
        voice.stop()
        if wasPaused {
            wasInterrupted = false
            SessionSpeaker.activate(keepsMusic: mixesWithMusic, for: self)
            sound.resume()
            SessionRemote.keepScreenOn(true)
            runClock()
        }
        handle(events, isNatural: false)
    }

    /// Ends early. What was done counts.
    func end() {
        guard page == .running else { return }
        now = Date()
        let wasPaused = isPaused
        _ = run.finish(now)
        if wasPaused {
            SessionSpeaker.activate(keepsMusic: mixesWithMusic, for: self)
            sound.resume()
        }
        finish(isNatural: false)
    }

    /// The page goes away. A session in the middle waits on the shelf.
    func close() {
        purchase?.cancel()
        switch page {
        case .intro:
            isStarting = false
            previewing?.cancel()
            if case .loading = voiceState { voiceState = .device }
            sound.stop()
            SessionSpeaker.deactivate(for: self)
        case .running:
            // Also what was counted or answered while it stood still.
            if isPaused { shelve() } else { pause() }
            clock?.cancel()
            voice.stop()
            sound.stop()
            remote.deactivate()
            SessionSpeaker.deactivate(for: self)
            if !isPrivate {
                app?.toasts.show(tr("Paused. Open the session again to go on.", "Pausiert. Öffne die Einheit wieder, dann geht es weiter."), symbol: "pause.circle.fill")
            }
        case .finished: break
        }
    }

    // MARK: Input

    func addCount(_ change: Int) {
        let known = step.flatMap { run.counts[$0.answerKey] } ?? 0
        run.count(max(0, count + change) - known)
    }

    func give(answer: String) { run.answer(answer) }
    func give(value: Double?) { run.measure(value) }

    // MARK: Clock

    private func tick() {
        guard page == .running, run.phase == .running else { return }
        let time = Date(), isLate = time.timeIntervalSince(now) > 5
        now = time
        // After a long sleep the steps that are over are passed first, without their sound.
        if !isLate { hear(at: time) }
        var copy = run
        let events = copy.tick(time)
        guard !events.isEmpty else { return }
        run = copy
        handle(events, isNatural: true)
    }

    private func hear(at time: Date) {
        guard var cursor else { return }
        let elapsed = run.elapsed(time), isBusy = voice.isBusy
        for action in cursor.advance(to: elapsed, isSpeaking: isBusy) { perform(action) }
        self.cursor = cursor
        if caption != cursor.caption { caption = cursor.caption }
        let isBreathing = cursor.breath(at: elapsed) != nil
        if isBreathing != isBreathingInside { isBreathingInside = isBreathing }
        if !isAdjusted, let explained = cursor.explainedAt {
            isAdjusted = true
            run.speechTakes(explained, step: run.index)
        } else if !cursor.isExplained, let left = run.remaining(time), left < 1 {
            // The voice needs longer than expected. A step never ends in the middle of a sentence.
            run.speechTakes(elapsed + 1.5, step: run.index)
        }
        let isAudible = voice.isAudible
        sound.duck(isAudible)
        if mixesWithMusic, isAudible != isQuiet {
            isQuiet = isAudible
            SessionSpeaker.quietOthers(isAudible)
        }
        countDown(time)
    }

    /// Three quiet ticks before an interval changes, so nobody has to look at the phone.
    private func countDown(_ time: Date) {
        guard voices.settings.hasTones, let step, item.ticksBeforeEnd(of: step), let left = run.remaining(time), left > 0 else { return }
        let second = Int(left.rounded(.up))
        guard second <= 3, second != lastSecond else { return }
        lastSecond = second
        sound.ring(.tick)
    }

    private func perform(_ action: GuideCursor.Action) {
        switch action {
        case .say(let clip): voice.say(clip, in: guide)
        case .bell: sound.ring(.bell)
        case .breath(let phase, let isSpoken):
            breathChanges += 1
            if isSpoken, voices.settings.speaks {
                voice.say(AudioGuide.cue(phase, language: guide.language), in: guide)
            } else if voices.settings.hasTones {
                switch phase {
                case .inhale, .topUp: sound.ring(.breatheIn, volume: phase == .topUp ? 0.5 : 0.8)
                case .exhale: sound.ring(.breatheOut, volume: 0.8)
                case .holdIn, .holdOut: break
                }
            }
        }
    }

    private func handle(_ events: [SessionEvent], isNatural: Bool) {
        if events.contains(.finished) { finish(isNatural: isNatural) } else { enter(isNatural: isNatural) }
    }

    /// A step begins, or goes on at `place`.
    private func enter(isNatural: Bool, at place: GuideCursor.Place? = nil) {
        if isNatural { ringEnd() }
        voice.stop()
        caption = nil
        isBreathingInside = false
        lastSecond = 0
        stepChanges += 1
        let segment = guide.segments.indices.contains(run.index) ? guide.segments[run.index] : nil
        cursor = segment.map { segment in place.map { GuideCursor(segment, at: $0, elapsed: run.elapsed(now)) } ?? GuideCursor(segment) }
        isAdjusted = cursor?.isExplained ?? true
        if isNatural, stepChanges > 1, item.isWorkout, voices.settings.hasTones { sound.ring(step?.step.kind == .rest ? .breatheOut : .go) }
        shelve()
        publish()
        hear(at: now)
    }

    private func ringEnd() {
        for action in cursor?.leave() ?? [] { perform(action) }
    }

    // MARK: End

    private func finish(isNatural: Bool) {
        let hadBell = isNatural && !(cursor?.leave() ?? []).isEmpty
        clock?.cancel()
        voice.stop()
        caption = nil
        cursor = nil
        page = .finished
        outcome = run.result == .done ? .done : run.result == .partly ? .partly : .tooLittle
        if hadBell { sound.ring(.bell) } else if outcome != .tooLittle, voices.settings.hasTones { sound.ring(.finish) }
        sound.stop(after: 7.5)
        remote.deactivate()
        SessionRemote.keepScreenOn(false)
        if !isPrivate { SessionShelf.clear(named: name) }
        wasDone = outcome != .done && current?.state == .done
        save()
        Task {
            try? await Task.sleep(for: .seconds(8))
            SessionSpeaker.deactivate(for: self)
        }
    }

    private func save() {
        guard let app else { return }
        for entry in run.measurements(on: day) { app.store.addMeasurement(entry.metric, entry.value, on: day, message: false) }
        if let state = run.result { mark(state) }
        #if os(iOS)
        guard item.isMindful, run.activeSeconds >= 60, !isPrivate, let sync = app.health.sync, let end = run.endedAt else { return }
        // For writing, Apple Health says whether it is allowed.
        guard sync.hasAccessBeenAsked, HKHealthStore().authorizationStatus(for: HKCategoryType(.mindfulSession)) == .sharingAuthorized else { return }
        let interval = DateInterval(start: end.addingTimeInterval(-run.activeSeconds), end: end)
        savedMindful = true
        Task { await sync.saveMindfulSession(interval) }
        #endif
    }

    /// The planned item as it is now: the watch or another device may have ticked it since the page was opened.
    private var current: PlannedItem? { planned.map { planned in app?.agenda(on: day).items.first { $0.id == planned.id } ?? planned } }

    private func mark(_ state: DoneMark.State) {
        guard let app else { return }
        if let planned = current {
            var mark = run.mark(for: planned) ?? planned.mark(state, seconds: run.activeSeconds.rounded(), answers: run.answers, at: run.endedAt)
            mark.state = state
            if let new = planned.merged(mark) { app.store.mark(planned, new) }
        } else {
            var answers = run.answers
            for (key, count) in run.counts where answers[key] == nil { answers[key] = "\(count)" }
            app.store.saveOwnSession(DoneMark(item: item.key, day: day, slot: slot, state: state, seconds: run.activeSeconds.rounded(), answers: answers, at: run.endedAt))
        }
    }

    /// The person decides that it was enough.
    func countAsDone() {
        guard page == .finished, outcome != .done else { return }
        mark(.done)
        outcome = .done
    }

    private func shelve() {
        guard !isPrivate else { return }
        var copy = run
        copy.pause(now)
        SessionShelf(name: name, day: day, savedAt: now, run: copy, place: cursor?.place).save()
    }

    private func publish() {
        guard page == .running, let step else { return }
        let round = item.roundText(step).map { " · " + HeraFormat.spoken($0) } ?? ""
        remote.show(title: step.headline + round, subtitle: item.title, seconds: step.seconds, elapsed: run.elapsed(now), isRunning: run.phase == .running)
    }
}
