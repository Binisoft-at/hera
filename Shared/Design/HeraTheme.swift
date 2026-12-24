import SwiftUI
import HeraCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Hera's colours, in one place: the roles of the Unison design system (docs/DESIGN.md). Every text colour has a contrast of at least
/// 4.5 : 1 on `background`, `card` and `raised`, in light and in dark. Colour is never the only signal: a word or an arrow always goes with it.
/// The colours of her body belong to the pictures of her and are never used for text, buttons or numbers.
enum Palette {
    static let background = Color(light: 0xF8F7F4, dark: 0x111727)
    static let card = Color(light: 0xFFFFFF, dark: 0x1B2438)
    static let raised = Color(light: 0xEFEEE9, dark: 0x25314A)
    /// Behind something that belongs to Hera herself, for example her card on Home.
    static let subtle = Color(light: 0xF0ECEF, dark: 0x25314A)
    /// Unlit ticks and empty ring tracks. Never text.
    static let track = Color(light: 0xDDE1E8, dark: 0x3C4860)
    static let hairline = Color(light: 0xD8DDE5, dark: 0x3C4860)
    /// The edge of something you can use, when the edge is all that shows it.
    static let control = Color(light: 0x6D7890, dark: 0x9AA9C2)
    static let text = Color(light: 0x17213B, dark: 0xF5F7FC)
    static let body = Color(light: 0x3C4863, dark: 0xD2DAE9)
    static let label = Color(light: 0x526078, dark: 0xB8C2D6)
    static let axis = Color(light: 0x5F6C84, dark: 0x9AA9C2)

    static let better = Color(light: 0x17653F, dark: 0x8DDAB0)
    static let worse = Color(light: 0x825500, dark: 0xF1CD79)
    /// The same two directions for bars, rings and lines, never for text: 3 : 1 on a card, and apart from each other also for people who
    /// don't see red or green.
    static let betterFill = Color(light: 0x17917A, dark: 0x2BA88B)
    static let worseFill = Color(light: 0xC97C12, dark: 0xCC8228)
    static let info = Color(light: 0x2459AE, dark: 0xA8C8FF)
    /// Everything that can be tapped. Text on a filled button is `onAccent`.
    static let accent = Color(light: 0xA52B50, dark: 0xFF9CB4)
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x17213B)
    /// The colour of the app icon. Only for large areas without text.
    static let brand = Color(light: 0xCF426F, dark: 0xCF426F)
    /// Only for errors and deleting.
    static let danger = Color(light: 0xAD2636, dark: 0xFFABB4)

    /// Zones 0–5. Bars and areas, never text: 3 : 1 on a card.
    static let zones: [Color] = [
        Color(light: 0x7D92A9, dark: 0x7F8FA3), Color(light: 0x4F8FD6, dark: 0x6BA8F0), Color(light: 0x2F9E6B, dark: 0x5FD39A),
        Color(light: 0xC97C12, dark: 0xF7B955), Color(light: 0xD9572B, dark: 0xFF8A5C), Color(light: 0xB42345, dark: 0xF2567A),
    ]
}

extension ScoreKind {
    /// For text and symbols.
    var ink: Color {
        switch self {
        case .strain: Color(light: 0xB3480F, dark: 0xFFB072)
        case .recovery: Color(light: 0x1B7A45, dark: 0x6FDC9A)
        case .sleep: Color(light: 0x4C54C4, dark: 0xA9B4FA)
        case .stress: Color(light: 0x0F7178, dark: 0x66CFD6)
        case .energy: Color(light: 0x806000, dark: 0xF6D155)
        case .nutrition: Color(light: 0x7B43B5, dark: 0xD3A9F5)
        }
    }

    /// For rings, bars and lines, from the start of the ring to its end.
    var gradient: [Color] {
        switch self {
        case .strain: [Color(light: 0xF6B04A, dark: 0xFFD08A), Color(light: 0xE0562B, dark: 0xFF7A4D)]
        case .recovery: [Color(light: 0x9BCF45, dark: 0xC9F27B), Color(light: 0x1E9A62, dark: 0x3CC98A)]
        case .sleep: [Color(light: 0x9AA6F5, dark: 0xC7D0FF), Color(light: 0x5A49C9, dark: 0x8A7CF0)]
        case .stress: [Color(light: 0x5CC7C2, dark: 0x9BE8DF), Color(light: 0x1C7F95, dark: 0x4AAFC4)]
        case .energy: [Color(light: 0xF3CF4E, dark: 0xFFE487), Color(light: 0xD18E12, dark: 0xF3B63C)]
        case .nutrition: [Color(light: 0xC79BF0, dark: 0xE3C4FF), Color(light: 0x8A4FC7, dark: 0xB384F0)]
        }
    }

    /// The round cap at the start of a ring lies just before 0°, where the gradient would show the colour of its end. So the first colour
    /// begins again halfway through the empty part.
    /// - Parameter share: how much of the ring is lit, 0…1.
    func ringGradient(filled share: Double) -> AngularGradient { Self.ringGradient(gradient, filled: share) }

    /// The same for a metric that is no `ScoreKind`: Body, Mind and Soul.
    static func ringGradient(_ colors: [Color], filled share: Double) -> AngularGradient {
        let turn = (1 + min(1, max(0, share))) / 2
        return AngularGradient(stops: [
            Gradient.Stop(color: colors[0], location: 0), Gradient.Stop(color: colors[1], location: 0.5),
            Gradient.Stop(color: colors[1], location: turn), Gradient.Stop(color: colors[0], location: turn),
        ], center: .center, startAngle: .degrees(0), endAngle: .degrees(360))
    }

    var barGradient: LinearGradient { LinearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing) }
}

extension MetricGroup {
    /// Metrics take the colour of the score they belong to.
    var tint: Color {
        switch self {
        // Only Biological Age has no colour of its own. It is an estimate, so it stays neutral; the accent is for what can be tapped.
        case .scores: Palette.body
        case .activity, .load, .fitness: ScoreKind.strain.ink
        case .signals, .body: ScoreKind.recovery.ink
        case .sleep: ScoreKind.sleep.ink
        case .mind: ScoreKind.stress.ink
        case .food: ScoreKind.nutrition.ink
        case .life: ScoreKind.energy.ink
        }
    }

    var gradient: [Color] {
        switch self {
        case .scores: [Palette.body, Palette.body]
        case .activity, .load, .fitness: ScoreKind.strain.gradient
        case .signals, .body: ScoreKind.recovery.gradient
        case .sleep: ScoreKind.sleep.gradient
        case .mind: ScoreKind.stress.gradient
        case .food: ScoreKind.nutrition.gradient
        case .life: ScoreKind.energy.gradient
        }
    }
}

extension MetricID {
    var scoreKind: ScoreKind? { ScoreKind.allCases.first { $0.metric == self } }
    private var pillar: HealthPillar? { HealthPillar.allCases.first { $0.metric == self } }
    var tint: Color { scoreKind?.ink ?? pillar?.ink ?? info.group.tint }
    var gradient: [Color] { scoreKind?.gradient ?? pillar?.gradient ?? info.group.gradient }
}

extension HealthPillar {
    /// For text and symbols. A pillar always has its symbol too, never only the colour.
    var ink: Color {
        switch self {
        case .body: ScoreKind.recovery.ink
        case .mind: Color(light: 0x2459AE, dark: 0xA8C8FF)
        case .soul: Color(light: 0x9C3A68, dark: 0xF5AFCB)
        }
    }

    var gradient: [Color] {
        switch self {
        case .body: ScoreKind.recovery.gradient
        case .mind: [Color(light: 0x7DB2F2, dark: 0xB9D9FF), Color(light: 0x2F6BC4, dark: 0x5E9BEA)]
        case .soul: [Color(light: 0xEFA0BD, dark: 0xFFC9DB), Color(light: 0xB84A7D, dark: 0xE0769F)]
        }
    }
}

extension Color {
    /// A colour that follows light and dark mode. The watch is always dark.
    init(light: UInt32, dark: UInt32) {
        #if os(watchOS)
        self.init(hex: dark)
        #elseif os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
        #else
        self.init(uiColor: UIColor { traits in UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }

    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

/// Distances and corners.
enum Space {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    /// Inside a card.
    static let large: CGFloat = 16
    /// From the edge of the screen to the cards.
    static let page: CGFloat = 20
    /// Between two groups of cards.
    static let section: CGFloat = 32
    static let corner: CGFloat = 24
    static let smallCorner: CGFloat = 16
}

/// How long things move. Nothing in Hera moves without a reason, and nothing moves forever.
enum Motion {
    static let fast = 0.16
    static let standard = 0.24
    /// One nod or one opening hand.
    static let gesture = 0.6
    static let celebration = 0.9
}
