import SwiftUI
import HeraCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Hera's colours, in one place. Every text colour has a contrast of at least 4.5 : 1 on `card` and on `background`,
/// in light and in dark. Colour is never the only signal: a word or an arrow always goes with it.
enum Palette {
    static let background = Color(light: 0xF5F2F0, dark: 0x131217)
    static let card = Color(light: 0xFFFFFF, dark: 0x201E26)
    static let raised = Color(light: 0xEFEAE8, dark: 0x2C2933)
    /// Unlit ticks and empty ring tracks. Never text.
    static let track = Color(light: 0xDDD6D5, dark: 0x3A3644)
    static let hairline = Color(light: 0xE4DEDC, dark: 0x35313E)
    static let text = Color(light: 0x1A181E, dark: 0xFFFFFF)
    static let body = Color(light: 0x45414C, dark: 0xCBC7D2)
    static let label = Color(light: 0x68636F, dark: 0xA9A4B4)
    static let axis = Color(light: 0x6F6A76, dark: 0x9A95A6)

    static let better = Color(light: 0x0B7562, dark: 0x3FCFB0)
    static let worse = Color(light: 0x9A5200, dark: 0xFFAE4A)
    static let info = Color(light: 0x1F61C4, dark: 0x86B4FF)
    static let accent = Color(light: 0xC73A4B, dark: 0xFF8676)
    /// Only for errors and deleting.
    static let danger = Color(light: 0xB3261E, dark: 0xFF7A70)

    /// Zones 0–5.
    static let zones: [Color] = [
        Color(light: 0x8FA3B8, dark: 0x7F8FA3), Color(light: 0x4F8FD6, dark: 0x6BA8F0), Color(light: 0x2F9E6B, dark: 0x5FD39A),
        Color(light: 0xD98A1F, dark: 0xF7B955), Color(light: 0xD9572B, dark: 0xFF8A5C), Color(light: 0xB42345, dark: 0xF2567A),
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
    func ringGradient(filled share: Double) -> AngularGradient {
        let turn = (1 + min(1, max(0, share))) / 2
        return AngularGradient(stops: [
            Gradient.Stop(color: gradient[0], location: 0), Gradient.Stop(color: gradient[1], location: 0.5),
            Gradient.Stop(color: gradient[1], location: turn), Gradient.Stop(color: gradient[0], location: turn),
        ], center: .center, startAngle: .degrees(0), endAngle: .degrees(360))
    }

    var barGradient: LinearGradient { LinearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing) }
}

extension MetricGroup {
    /// Metrics take the colour of the score they belong to.
    var tint: Color {
        switch self {
        case .scores: Palette.accent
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
        case .scores: [Palette.accent, Palette.accent]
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
    var tint: Color { scoreKind?.ink ?? info.group.tint }
    var gradient: [Color] { scoreKind?.gradient ?? info.group.gradient }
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

/// Distances and corners. Four sizes are enough for the whole app.
enum Space {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let section: CGFloat = 32
    static let corner: CGFloat = 22
    static let smallCorner: CGFloat = 16
}
