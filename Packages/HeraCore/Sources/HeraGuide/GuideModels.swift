import Foundation
import HeraBase

/// Where a statement comes from. The links are the ones the engines were designed with.
public struct GuideSource: Hashable, Sendable, Identifiable {
    public var title: LocalText
    public var address: String

    public init(_ title: LocalText, _ address: String) {
        self.title = title
        self.address = address
    }

    public var id: String { address }
    /// nil only if the address can't be a link; the row then shows the title alone.
    public var url: URL? { URL(string: address) }
}

/// One symbol, a short title and one or two sentences: a tip, a fact or a step on any page of the guide.
public struct GuideTip: Hashable, Sendable, Identifiable {
    /// SF Symbol.
    public var symbol: String
    public var title: LocalText
    public var text: LocalText

    public init(_ symbol: String, _ title: LocalText, _ text: LocalText) {
        self.symbol = symbol
        self.title = title
        self.text = text
    }

    public var id: String { title.en }
}

/// Everything the detail page of a metric says besides the numbers.
public struct MetricGuide: Hashable, Sendable, Identifiable {
    /// What the list of tips is about. Not every number should go up or down.
    public enum TipKind: String, CaseIterable, Sendable {
        /// Things that help.
        case improve
        /// What to look at, where "better" would be the wrong word.
        case watch

        public var title: String {
            switch self {
            case .improve: tr("What helps", "Was hilft")
            case .watch: tr("What to look at", "Worauf du schauen kannst")
            }
        }
    }

    public var id: MetricID
    public var whatItIs: LocalText
    public var whyItMatters: LocalText
    public var tipKind: TipKind
    public var howToImprove: [GuideTip]
    public var howFast: LocalText
    public var howHeraGetsIt: LocalText
    public var goodToKnow: LocalText
    /// Empty where a number is plain counting and needs no study.
    public var sources: [GuideSource]

    public init(_ id: MetricID, whatItIs: LocalText, whyItMatters: LocalText, tipKind: TipKind = .improve,
                howToImprove: [GuideTip], howFast: LocalText, howHeraGetsIt: LocalText, goodToKnow: LocalText,
                sources: [GuideSource] = []) {
        self.id = id
        self.whatItIs = whatItIs
        self.whyItMatters = whyItMatters
        self.tipKind = tipKind
        self.howToImprove = howToImprove
        self.howFast = howFast
        self.howHeraGetsIt = howHeraGetsIt
        self.goodToKnow = goodToKnow
        self.sources = sources
    }
}

/// The headings of a guide, the same on every page.
public enum GuideHeading: String, CaseIterable, Sendable {
    case whatItIs, whyItMatters, howFast, howHeraGetsIt, goodToKnow, sources
    case howItIsCalculated, notIncluded, otherApps

    public var title: String {
        switch self {
        case .whatItIs: tr("What it is", "Was das ist")
        case .whyItMatters: tr("Why it matters", "Warum es zählt")
        case .howFast: tr("How fast it changes", "Wie schnell sich das ändert")
        case .howHeraGetsIt: tr("Where the number comes from", "Woher die Zahl kommt")
        case .goodToKnow: tr("Good to know", "Gut zu wissen")
        case .sources: tr("Sources", "Quellen")
        case .howItIsCalculated: tr("How Hera calculates this", "So rechnet Hera")
        case .notIncluded: tr("What doesn't count", "Was nicht mitzählt")
        case .otherApps: tr("Why other apps show another number", "Warum andere Apps etwas anderes zeigen")
        }
    }
}

/// Both languages of a text. In German a percent sign must not slip into the next line, so its space doesn't break.
func both(_ english: String, _ german: String) -> LocalText {
    LocalText(english, german.replacingOccurrences(of: " %", with: "\u{00A0}%"))
}

/// `alone` is what people without `app` read instead.
func both(_ english: String, _ german: String, _ app: SiblingApp, alone: (en: String, de: String)) -> LocalText {
    var text = both(english, german)
    let other = both(alone.en, alone.de)
    text.alone = LocalText.Alone(app, other.en, other.de)
    return text
}

/// The tables below stay readable when a tip is one short call.
func tip(_ symbol: String, _ titleEN: String, _ titleDE: String, _ textEN: String, _ textDE: String) -> GuideTip {
    GuideTip(symbol, both(titleEN, titleDE), both(textEN, textDE))
}

func tip(_ symbol: String, _ titleEN: String, _ titleDE: String, _ textEN: String, _ textDE: String, _ app: SiblingApp,
         alone: (en: String, de: String)) -> GuideTip {
    GuideTip(symbol, both(titleEN, titleDE), both(textEN, textDE, app, alone: alone))
}

/// A part of the guide that only makes sense with one of our other apps.
public protocol SiblingPart {
    /// nil when it holds for everybody.
    var app: SiblingApp? { get }
}

public extension Sequence where Element: SiblingPart {
    /// Without the parts about apps this person doesn't have.
    var shown: [Element] { filter { $0.app.map(SiblingApps.knows) ?? true } }
}
