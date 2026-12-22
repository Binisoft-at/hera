import Foundation

/// An endless background sound made of filtered noise and a few sine waves. It needs no audio files, never repeats itself, and costs little
/// enough to run while the phone is locked. Pure arithmetic, so it is tested on Linux; the app only passes the samples on to the speaker.
///
/// One generator belongs to one audio thread. Nothing in it is allocated while it renders.
public final class SoundGenerator: @unchecked Sendable {
    public let sound: BackgroundSound
    private let rate: Float
    private var noise: Noise
    private var left: Side, right: Side
    private var seconds = 0.0

    // Ocean: where in the current wave, and how long it takes.
    private var wave = 0.0, waveSeconds = 9.0
    // Wind and rain: slow targets the sound drifts to.
    private var pitch: Float = 420, pitchTarget: Float = 420, gust: Float = 0.5, gustTarget: Float = 0.5
    private var drop: Float = 0, dropSide: Float = 0.5
    private var dropFilter: BandPass
    // Night: crickets.
    private var untilChirp = 0.8, chirps = 0, chirpTime = 0.0, chirpPitch = 4_500.0, chirpSide: Float = 0.5
    // Soft tone and bowls.
    private var tones: [Tone]
    private var bowls: [Bowl]
    private var untilBowl = 1.5

    public init(_ sound: BackgroundSound, sampleRate: Double = 48_000, seed: UInt64 = 20_261_222) {
        self.sound = sound
        rate = Float(sampleRate)
        noise = Noise(seed: seed)
        left = Side(sound, rate: rate)
        right = Side(sound, rate: rate)
        dropFilter = BandPass(frequency: 3_000, width: 0.2, rate: rate)
        // An open fifth with slightly detuned partners: calm, and it slowly beats by itself.
        tones = [(98.0, 0.30), (98.35, 0.30), (146.83, 0.17), (147.21, 0.17), (196.0, 0.09), (293.66, 0.04)].map {
            Tone(frequency: $0.0, rate: sampleRate, level: Float($0.1))
        }
        bowls = Array(repeating: Bowl(), count: 4)
    }

    /// Fills two channels with the next `frames` samples, each between −1 and 1.
    public func render(_ frames: Int, left leftOut: UnsafeMutablePointer<Float>, right rightOut: UnsafeMutablePointer<Float>) {
        let step = 1 / Double(rate)
        for index in 0..<frames {
            let sample: (Float, Float) = switch sound {
            case .silence: (0, 0)
            case .rain: rain()
            case .ocean: ocean(step)
            case .wind: wind()
            case .night: night(step)
            case .drone: drone(step)
            case .bowls: singingBowls(step)
            case .brownNoise: (left.brown.next(noise.next()) * 0.6, right.brown.next(noise.next()) * 0.6)
            case .pinkNoise: (left.pink.next(noise.next()) * 0.5, right.pink.next(noise.next()) * 0.5)
            }
            leftOut[index] = Self.soft(sample.0)
            rightOut[index] = Self.soft(sample.1)
        }
    }

    /// For tests.
    public func samples(_ frames: Int) -> (left: [Float], right: [Float]) {
        var a = [Float](repeating: 0, count: frames), b = a
        a.withUnsafeMutableBufferPointer { a in
            b.withUnsafeMutableBufferPointer { b in
                guard let left = a.baseAddress, let right = b.baseAddress else { return }
                render(frames, left: left, right: right)
            }
        }
        return (a, b)
    }

    /// Rounds off peaks instead of cutting them, which would crackle.
    private static func soft(_ value: Float) -> Float {
        let x = max(-1.5, min(1.5, value))
        return x - x * x * x * 4 / 27
    }

    // MARK: Weather and water

    private func rain() -> (Float, Float) {
        func bed(_ side: inout Side) -> Float {
            let pink = side.pink.next(noise.next())
            return side.low.next(pink - side.high.next(pink)) * 0.8
        }
        var l = bed(&left), r = bed(&right)
        // Single drops near the ear, about thirty a second.
        if noise.unit() < 30 / rate {
            drop = 0.2 + 0.5 * noise.unit()
            dropSide = noise.unit()
            dropFilter.set(frequency: 1_800 + 4_200 * noise.unit(), rate: rate)
        }
        if drop > 0.001 {
            let tick = dropFilter.next(noise.next()) * drop
            drop *= 1 - 170 / rate
            l += tick * (1 - dropSide)
            r += tick * dropSide
        }
        let far = left.brown.next(noise.next()) * 0.14
        return (l + far, r + far)
    }

    private func ocean(_ step: Double) -> (Float, Float) {
        wave += step / waveSeconds
        if wave >= 1 {
            wave -= 1
            waveSeconds = 7.5 + 5.5 * Double(noise.unit())
        }
        // Rolls in quickly, runs out slowly.
        let rise = 0.36
        let height = Float(wave < rise ? pow(wave / rise, 2) : pow(1 - (wave - rise) / (1 - rise), 1.7))
        let level = 0.2 + 0.8 * height, open = 260 + 1_500 * height
        left.low.set(cutoff: open, rate: rate)
        right.low.set(cutoff: open * 1.06, rate: rate)
        let l = left.pink.next(noise.next()) * 0.7 + left.brown.next(noise.next()) * 0.6
        let r = right.pink.next(noise.next()) * 0.7 + right.brown.next(noise.next()) * 0.6
        return (left.low.next(l) * level * 1.3, right.low.next(r) * level * 1.3)
    }

    private func wind() -> (Float, Float) {
        if noise.unit() < 0.4 / rate { pitchTarget = 260 + 620 * noise.unit() }
        if noise.unit() < 0.3 / rate { gustTarget = 0.3 + 0.7 * noise.unit() }
        pitch += (pitchTarget - pitch) * (0.9 / rate)
        gust += (gustTarget - gust) * (1.3 / rate)
        left.band.set(frequency: pitch, rate: rate)
        right.band.set(frequency: pitch * 1.09, rate: rate)
        let bed = left.brown.next(noise.next()) * 0.2
        return (left.band.next(left.pink.next(noise.next())) * gust * 2.2 + bed, right.band.next(right.pink.next(noise.next())) * gust * 2.2 + bed)
    }

    private func night(_ step: Double) -> (Float, Float) {
        let l = left.low.next(left.brown.next(noise.next())) * 0.5, r = right.low.next(right.brown.next(noise.next())) * 0.5
        guard chirps > 0 else {
            untilChirp -= step
            if untilChirp <= 0 {
                chirps = 3 + Int(noise.unit() * 2)
                chirpTime = 0
                chirpPitch = 4_250 + 650 * Double(noise.unit())
                chirpSide = 0.15 + 0.7 * noise.unit()
                untilChirp = 0.6 + 1.1 * Double(noise.unit())
            }
            return (l, r)
        }
        // One chirp: 18 ms of tone, 34 ms of silence.
        let length = 0.018
        var chirp: Float = 0
        if chirpTime < length { chirp = Float(sin(2 * .pi * chirpPitch * chirpTime) * sin(.pi * chirpTime / length)) * 0.045 }
        chirpTime += step
        if chirpTime > 0.052 {
            chirps -= 1
            chirpTime = 0
        }
        return (l + chirp * (1 - chirpSide), r + chirp * chirpSide)
    }

    // MARK: Tones

    private func drone(_ step: Double) -> (Float, Float) {
        seconds += step
        // Swells about as slowly as a resting breath.
        let swell = Float(0.76 + 0.24 * sin(2 * .pi * seconds / 14))
        var l: Float = 0, r: Float = 0
        for index in tones.indices {
            let value = tones[index].next()
            let isLeft = index.isMultiple(of: 2)
            l += value * (isLeft ? 1 : 0.55)
            r += value * (isLeft ? 0.55 : 1)
        }
        let air = left.low.next(left.pink.next(noise.next())) * 0.05
        return ((l * 0.42 + air) * swell, (r * 0.42 + air) * swell)
    }

    private func singingBowls(_ step: Double) -> (Float, Float) {
        let bed = drone(step)
        untilBowl -= step
        if untilBowl <= 0, let free = bowls.firstIndex(where: { $0.isSilent }) {
            let notes: [Double] = [196, 261.63, 293.66, 392]
            let note = notes[min(notes.count - 1, Int(noise.unit() * Float(notes.count)))]
            bowls[free].strike(note, rate: Double(rate), level: 0.13 + 0.09 * noise.unit(), side: 0.2 + 0.6 * noise.unit())
            untilBowl = 8 + 12 * Double(noise.unit())
        }
        var l = bed.0 * 0.4, r = bed.1 * 0.4
        for index in bowls.indices where !bowls[index].isSilent {
            let value = bowls[index].next()
            l += value * (1 - bowls[index].side)
            r += value * bowls[index].side
        }
        return (l, r)
    }
}

/// Short sounds: a bowl for the start and the end, soft tones for the breath, ticks before an interval changes.
public enum Chime: String, CaseIterable, Sendable {
    case bell, breatheIn, breatheOut, tick, go, finish

    /// One channel, between −1 and 1, silent at both ends so nothing clicks.
    public func samples(sampleRate rate: Double = 48_000) -> [Float] {
        switch self {
        case .bell: Self.bowl(220, seconds: 7, rate: rate)
        case .breatheIn: Self.tone([(329.63, 1), (493.88, 0.35)], seconds: 1.6, attack: 0.25, rate: rate, level: 0.3)
        case .breatheOut: Self.tone([(246.94, 1), (369.99, 0.3)], seconds: 1.9, attack: 0.25, rate: rate, level: 0.3)
        case .tick: Self.tone([(880, 1)], seconds: 0.12, attack: 0.004, rate: rate, level: 0.35)
        case .go: Self.tone([(1_174.66, 1), (587.33, 0.5)], seconds: 0.5, attack: 0.004, rate: rate, level: 0.42)
        case .finish: Self.chord([(392, 0), (493.88, 0.16), (587.33, 0.32), (783.99, 0.52)], seconds: 3.4, rate: rate)
        }
    }

    private static func bowl(_ note: Double, seconds: Double, rate: Double) -> [Float] {
        var bowl = Bowl()
        bowl.strike(note, rate: rate, level: 0.5, side: 0.5)
        let count = Int(seconds * rate)
        return faded((0..<count).map { _ in bowl.next() }, rate: rate)
    }

    private static func tone(_ parts: [(frequency: Double, level: Double)], seconds: Double, attack: Double, rate: Double, level: Double) -> [Float] {
        let count = Int(seconds * rate), whole = parts.reduce(0) { $0 + $1.level }
        let samples = (0..<count).map { index -> Float in
            let time = Double(index) / rate
            let rise = min(1, time / attack), fall = exp(-4 * time / seconds)
            let sum = parts.reduce(0) { $0 + sin(2 * .pi * $1.frequency * time) * $1.level }
            return Float(sum / whole * rise * fall * level)
        }
        return faded(samples, rate: rate)
    }

    private static func chord(_ notes: [(frequency: Double, start: Double)], seconds: Double, rate: Double) -> [Float] {
        var result = [Float](repeating: 0, count: Int(seconds * rate))
        for note in notes {
            let first = Int(note.start * rate)
            let part = tone([(note.frequency, 1), (note.frequency * 2, 0.2)], seconds: seconds - note.start, attack: 0.01, rate: rate, level: 0.2)
            for (index, value) in part.enumerated() where first + index < result.count { result[first + index] += value }
        }
        return result
    }

    private static func faded(_ samples: [Float], rate: Double) -> [Float] {
        var result = samples
        let tail = min(result.count, Int(0.03 * rate))
        for index in 0..<tail { result[result.count - 1 - index] *= Float(index) / Float(tail) }
        return result
    }
}

// MARK: - Building blocks

/// White noise (xorshift64*). Quick, and the same for the same seed.
private struct Noise {
    private var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 1 : seed }

    private mutating func bits() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 2_685_821_657_736_338_717
    }

    /// −1…1
    mutating func next() -> Float { unit() * 2 - 1 }
    /// 0…1
    mutating func unit() -> Float { Float(bits() >> 40) / 16_777_216 }
}

/// Paul Kellet's filter: noise with the same energy in every octave.
private struct PinkFilter {
    private var a: Float = 0, b: Float = 0, c: Float = 0, d: Float = 0, e: Float = 0, f: Float = 0, g: Float = 0

    mutating func next(_ white: Float) -> Float {
        a = 0.99886 * a + white * 0.0555179
        b = 0.99332 * b + white * 0.0750759
        c = 0.969 * c + white * 0.153852
        d = 0.8665 * d + white * 0.3104856
        e = 0.55 * e + white * 0.5329522
        f = -0.7616 * f - white * 0.016898
        let sum = a + b + c + d + e + f + g + white * 0.5362
        g = white * 0.115926
        return sum * 0.11
    }
}

/// Deeper than pink noise: every step stays near the last one.
private struct BrownFilter {
    private var last: Float = 0

    mutating func next(_ white: Float) -> Float {
        last = (last + 0.02 * white) / 1.02
        return last * 3.5
    }
}

private struct LowPass {
    private var last: Float = 0
    private var share: Float

    init(cutoff: Float, rate: Float) { share = 1 - exp(-2 * .pi * cutoff / rate) }

    /// Cheap enough for every sample: exact below about a tenth of the sample rate.
    mutating func set(cutoff: Float, rate: Float) {
        let x = 2 * .pi * cutoff / rate
        share = x / (1 + x)
    }

    mutating func next(_ value: Float) -> Float {
        last += share * (value - last)
        return last
    }
}

private struct BandPass {
    private var low: Float = 0, band: Float = 0
    private var speed: Float
    private let damping: Float

    /// - width: 0.2 rings, 1 is wide.
    init(frequency: Float, width: Float, rate: Float) {
        damping = width
        speed = 0
        set(frequency: frequency, rate: rate)
    }

    mutating func set(frequency: Float, rate: Float) { speed = 2 * sin(.pi * min(frequency, rate / 7) / rate) }

    mutating func next(_ value: Float) -> Float {
        low += speed * band
        band += speed * (value - low - damping * band)
        return band * damping
    }
}

/// The filters of one ear.
private struct Side {
    var pink = PinkFilter()
    var brown = BrownFilter()
    var low: LowPass
    var high: LowPass
    var band: BandPass

    init(_ sound: BackgroundSound, rate: Float) {
        let cutoff: Float = switch sound {
        case .rain: 6_000
        case .night: 700
        default: 2_600
        }
        low = LowPass(cutoff: cutoff, rate: rate)
        high = LowPass(cutoff: 350, rate: rate)
        band = BandPass(frequency: 420, width: 0.8, rate: rate)
    }
}

/// A sine wave without calling `sin` for every sample: a point that turns around a circle.
private struct Tone {
    private var x = 0.0, y = 1.0
    private let turnSin: Double, turnCos: Double
    private var level: Double
    private let fade: Double

    init(frequency: Double, rate: Double, level: Float, fade: Double = 1) {
        let angle = 2 * .pi * min(frequency, rate / 2.2) / rate
        turnSin = sin(angle)
        turnCos = cos(angle)
        self.level = Double(level)
        self.fade = fade
    }

    mutating func next() -> Float {
        let nextX = x * turnCos + y * turnSin
        y = y * turnCos - x * turnSin
        x = nextX
        level *= fade
        // Rounding would let the circle grow or shrink over hours.
        let correction = 1.5 - 0.5 * (x * x + y * y)
        x *= correction
        y *= correction
        return Float(x * level)
    }
}

/// A struck singing bowl: a few tones that don't fit together exactly, each with a slightly detuned partner, fading one after the other.
private struct Bowl {
    private var parts: (Tone, Tone, Tone, Tone, Tone, Tone)?
    private var age = 0, length = 0, attack = 1
    private(set) var side: Float = 0.5

    var isSilent: Bool { age >= length }

    mutating func strike(_ note: Double, rate: Double, level: Float, side: Float) {
        func part(_ ratio: Double, _ share: Float, _ seconds: Double, _ beat: Double = 0) -> Tone {
            Tone(frequency: note * ratio + beat, rate: rate, level: level * share, fade: exp(-1 / (seconds * rate)))
        }
        parts = (part(1, 0.62, 3.2), part(1, 0.38, 3.2, 0.6), part(2.76, 0.32, 2), part(2.76, 0.2, 2, 1.1), part(5.4, 0.16, 1.1), part(8.93, 0.06, 0.6))
        age = 0
        length = Int(9 * rate)
        attack = max(1, Int(0.006 * rate))
        self.side = side
    }

    mutating func next() -> Float {
        guard age < length, parts != nil else { return 0 }
        var sum: Float = 0
        sum += parts?.0.next() ?? 0
        sum += parts?.1.next() ?? 0
        sum += parts?.2.next() ?? 0
        sum += parts?.3.next() ?? 0
        sum += parts?.4.next() ?? 0
        sum += parts?.5.next() ?? 0
        let rise = age < attack ? Float(age) / Float(attack) : 1
        age += 1
        return sum * rise
    }
}
