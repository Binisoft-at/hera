import SwiftUI
import HeraCore

/// Body, Mind and Soul as three parts of one ring, 0…100 each. `body` is taken by View.
struct HealthRing: View {
    let body_: Double?
    let mind: Double?
    let soul: Double?
    let value: Double?
    var size: CGFloat
    var line: CGFloat

    init(body: Double?, mind: Double?, soul: Double?, value: Double?, size: CGFloat, line: CGFloat) {
        body_ = body
        self.mind = mind
        self.soul = soul
        self.value = value
        self.size = size
        self.line = line
    }

    var body: some View { Circle().strokeBorder(Palette.track, lineWidth: line).frame(width: size, height: size) }
}
