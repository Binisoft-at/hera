import Foundation
import HeraBase

public struct SisterScorePart: Codable, Equatable, Sendable {
    public var id: String
    public var value: Double
    public var weight: Double
    public var title: LocalText

    public init(id: String, value: Double, weight: Double, title: LocalText) {
        self.id = id
        self.value = value
        self.weight = weight
        self.title = title
    }
}

public struct SisterTip: Codable, Equatable, Sendable {
    public var text: LocalText
    public var url: URL?

    public init(text: LocalText, url: URL? = nil) {
        self.text = text
        self.url = url
    }
}

/// One finished score of Maria, George or Nina for one day.
public struct SisterScore: Codable, Equatable, Sendable {
    public var kind: SisterScoreKind
    public var day: DayKey
    /// 0…100.
    public var value: Double
    public var confidence: Confidence
    public var isRunning: Bool
    public var parts: [SisterScorePart]
    public var tip: SisterTip?
    public var scoreVersion: Int

    public init(kind: SisterScoreKind, day: DayKey, value: Double, confidence: Confidence = .low, isRunning: Bool = false, parts: [SisterScorePart] = [],
                tip: SisterTip? = nil, scoreVersion: Int = 1) {
        self.kind = kind
        self.day = day
        self.value = value
        self.confidence = confidence
        self.isRunning = isRunning
        self.parts = parts
        self.tip = tip
        self.scoreVersion = scoreVersion
    }
}
