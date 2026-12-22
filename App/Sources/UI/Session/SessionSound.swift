import AVFoundation
import BinisoftKit
import HeraCore

/// Background sound, bells and tones of a session. Everything is calculated while it plays; there are no audio files.
/// The engine also keeps the app awake while the phone is locked, so the steps go on in the pocket.
@MainActor
final class SessionSound {
    private let engine = AVAudioEngine()
    private let ambience = AVAudioMixerNode()
    private var source: AVAudioSourceNode?
    private var bells: [AVAudioPlayerNode] = []
    private var nextBell = 0
    private var chimes: [Chime: AVAudioPCMBuffer] = [:]
    private var isBuilt = false
    private var shouldRun = false
    private var isDucked = false
    /// Another sound was chosen; it begins when the old one has faded out.
    private var isChanging = false
    private var fade: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var watcher: NSObjectProtocol?
    private(set) var sound: BackgroundSound = .silence

    /// 0…1
    var volume: Float = 0.5 { didSet { if shouldRun { fadeAmbience(seconds: 0.3) } } }

    /// Starts the engine; false when there is no speaker at all. Call it after the audio session is active.
    @discardableResult
    func start(_ sound: BackgroundSound) async -> Bool {
        ending?.cancel()
        ending = nil
        guard build() else { return false }
        shouldRun = true
        if chimes.isEmpty { await loadChimes() }
        guard shouldRun, run() else { return false }
        play(sound)
        return true
    }

    func pause() {
        guard shouldRun else { return }
        shouldRun = false
        fade?.cancel()
        engine.pause()
    }

    func resume() {
        guard isBuilt, !shouldRun else { return }
        shouldRun = true
        if run() { fadeAmbience(seconds: 0.8) }
    }

    /// Fades out and lets the last bell ring.
    func stop(after seconds: Double = 0) {
        guard isBuilt else { return }
        guard seconds > 0, engine.isRunning else { end(); return }
        sound = .silence
        fadeAmbience(seconds: min(seconds, 3))
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.end()
        }
    }

    private func end() {
        shouldRun = false
        isChanging = false
        fade?.cancel()
        ending?.cancel()
        ending = nil
        ambience.outputVolume = 0
        bells.forEach { $0.stop() }
        engine.stop()
        remove(source)
        source = nil
        sound = .silence
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
    }

    // MARK: Bells

    func ring(_ chime: Chime, volume: Float = 1) {
        guard shouldRun, engine.isRunning, let buffer = chimes[chime], !bells.isEmpty else { return }
        let player = bells[nextBell]
        nextBell = (nextBell + 1) % bells.count
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    // MARK: Background

    func play(_ sound: BackgroundSound) {
        guard isBuilt, sound != self.sound || source == nil else { return }
        let isFirst = self.sound == .silence
        self.sound = sound
        guard isFirst else {
            // Crossing over would need two sources; a short dip is just as calm.
            isChanging = true
            fadeAmbience(seconds: 0.5)
            return
        }
        ambience.outputVolume = 0
        install()
    }

    /// The voice stays in front.
    func duck(_ isDucked: Bool) {
        guard isDucked != self.isDucked else { return }
        self.isDucked = isDucked
        if shouldRun { fadeAmbience(seconds: isDucked ? 0.35 : 1.2) }
    }

    private func install() {
        isChanging = false
        remove(source)
        let rate = Self.rate(of: engine)
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let node = Self.node(SoundGenerator(sound, sampleRate: rate, seed: .random(in: 1...UInt64.max)), format: format)
        engine.attach(node)
        engine.connect(node, to: ambience, format: format)
        source = node
        fadeAmbience(seconds: 1.6)
    }

    private func remove(_ node: AVAudioSourceNode?) {
        guard let node else { return }
        engine.disconnectNodeOutput(node)
        engine.detach(node)
    }

    /// Built outside of the main actor, because the audio thread calls the block.
    nonisolated private static func node(_ generator: SoundGenerator, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count >= 2, let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            generator.render(Int(frameCount), left: left, right: right)
            return noErr
        }
    }

    // MARK: Engine

    private static func rate(of engine: AVAudioEngine) -> Double {
        let format = engine.outputNode.outputFormat(forBus: 0)
        return format.channelCount > 0 ? format.sampleRate : 0
    }

    private func build() -> Bool {
        guard !isBuilt else { return true }
        let rate = Self.rate(of: engine)
        // A Mac without any output has no format; connecting would end the app.
        guard rate > 0, let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return false }
        engine.attach(ambience)
        engine.connect(ambience, to: engine.mainMixerNode, format: nil)
        ambience.outputVolume = 0
        bells = (0..<4).map { _ in AVAudioPlayerNode() }
        for player in bells {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: mono)
        }
        isBuilt = true
        return true
    }

    private func run() -> Bool {
        watch()
        guard !engine.isRunning else { return true }
        engine.prepare()
        do {
            try engine.start()
            // After a stop the players only look as if they were playing. The next bell starts them again.
            bells.forEach { $0.stop() }
            return true
        } catch {
            AppLog.warning("Session sound didn't start: \(error.localizedDescription)", category: "session")
            return false
        }
    }

    /// New headphones or another sample rate stop the engine.
    private func watch() {
        guard watcher == nil else { return }
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.shouldRun else { return }
                _ = self.run()
            }
        }
    }

    private func loadChimes() async {
        guard let first = bells.first else { return }
        let format = first.outputFormat(forBus: 0), rate = format.sampleRate
        let samples = await Task.detached(priority: .userInitiated) {
            Chime.allCases.map { ($0, $0.samples(sampleRate: rate)) }
        }.value
        for (chime, values) in samples {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(values.count)), let channel = buffer.floatChannelData?[0] else { continue }
            buffer.frameLength = AVAudioFrameCount(values.count)
            for (index, value) in values.enumerated() { channel[index] = value }
            chimes[chime] = buffer
        }
    }

    private func fadeAmbience(seconds: Double) {
        fade?.cancel()
        let start = ambience.outputVolume
        let end: Float = isChanging || sound == .silence ? 0 : volume * (isDucked ? 0.4 : 1)
        let count = max(1, Int(seconds / 0.04))
        fade = Task { [weak self] in
            for step in 1...count {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self else { return }
                self.ambience.outputVolume = start + (end - start) * Float(step) / Float(count)
            }
            guard let self, self.isChanging else { return }
            self.install()
        }
    }
}

/// How Hera shares the speaker with other apps. The Mac has nothing like it.
@MainActor
enum SessionSpeaker {
    /// The last one who asked for the speaker. An older session that rings out must not silence a new one.
    private static var owner: ObjectIdentifier?

    /// - Parameter keepsMusic: music that is already playing goes on. Then the lock screen belongs to the music app.
    static func activate(keepsMusic: Bool, for user: AnyObject) {
        owner = ObjectIdentifier(user)
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: keepsMusic ? [.mixWithOthers] : [])
            try session.setActive(true)
        } catch {
            AppLog.warning("Audio session didn't start: \(error.localizedDescription)", category: "session")
        }
        #endif
    }

    static func deactivate(for user: AnyObject) {
        guard owner == ObjectIdentifier(user) else { return }
        owner = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    static var isMusicPlaying: Bool {
        #if os(iOS)
        return AVAudioSession.sharedInstance().isOtherAudioPlaying
        #else
        return false
        #endif
    }

    /// Turns the music of another app down while Hera speaks.
    static func quietOthers(_ isQuiet: Bool) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: isQuiet ? [.mixWithOthers, .duckOthers] : [.mixWithOthers])
        #endif
    }
}
