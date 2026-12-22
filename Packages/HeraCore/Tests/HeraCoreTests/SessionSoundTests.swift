import Foundation
import Testing
@testable import HeraCore

@Suite("Background sounds and chimes")
struct SessionSoundTests {
    private func loudness(_ samples: [Float]) -> Float { (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot() }

    @Test("Every sound is audible, never too loud and different on both ears", arguments: BackgroundSound.allCases)
    func sounds(_ sound: BackgroundSound) {
        let seconds = 12, rate = 24_000
        let (left, right) = SoundGenerator(sound, sampleRate: Double(rate)).samples(seconds * rate)
        #expect(left.allSatisfy { $0.isFinite && abs($0) <= 1 } && right.allSatisfy { $0.isFinite && abs($0) <= 1 })
        guard sound != .silence else { #expect(loudness(left) == 0 && loudness(right) == 0); return }
        #expect(loudness(left) > 0.02 && loudness(left) < 0.4, "\(sound): \(loudness(left))")
        #expect(loudness(right) > 0.02 && loudness(right) < 0.4, "\(sound): \(loudness(right))")
        #expect(left != right)
        // No constant offset, which would crackle at the start and the end.
        #expect(abs(left.reduce(0, +) / Float(left.count)) < 0.03)
    }

    @Test("The same seed gives the same sound, whatever the size of the pieces")
    func pieces() {
        let whole = SoundGenerator(.ocean, seed: 7).samples(4_096).left
        let source = SoundGenerator(.ocean, seed: 7)
        #expect((source.samples(1_000).left + source.samples(3_096).left) == whole)
        #expect(SoundGenerator(.ocean, seed: 8).samples(4_096).left != whole)
        #expect(SoundGenerator(.rain, seed: 0).samples(100).left.contains { $0 != 0 })
    }

    @Test("A tone keeps its strength for hours")
    func stable() {
        let source = SoundGenerator(.drone, sampleRate: 8_000)
        let first = loudness(source.samples(8_000 * 14).left)
        for _ in 0..<20 { _ = source.samples(8_000 * 14) }
        #expect(abs(loudness(source.samples(8_000 * 14).left) - first) < 0.01)
    }

    @Test("Chimes begin and end in silence", arguments: Chime.allCases, [44_100.0, 48_000])
    func chimes(_ chime: Chime, _ rate: Double) throws {
        let samples = chime.samples(sampleRate: rate)
        #expect(samples.count > Int(0.1 * rate) && samples.count <= Int(7 * rate))
        #expect(samples.allSatisfy { $0.isFinite && abs($0) <= 1 })
        let first = try #require(samples.first), last = try #require(samples.last)
        #expect(abs(first) < 0.02 && abs(last) < 0.001)
        #expect((samples.map(abs).max() ?? 0) > 0.1)
    }
}
