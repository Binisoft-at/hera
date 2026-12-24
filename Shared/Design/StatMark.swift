import SwiftUI
import HeraCore

/// The short sign before a number: "Ø", "max" or a symbol. VoiceOver says the word.
struct StatMark: View {
    let sign: StatSign

    var body: some View { sign.inline.accessibilityLabel(sign.spoken) }
}

extension StatSign {
    /// For the middle of a text: `Text("\(sign.inline) 58 ms")`.
    var inline: Text {
        switch mark {
        case .text(let text): Text(verbatim: text.text)
        case .symbol(let name): Text(Image(systemName: name))
        }
    }
}
