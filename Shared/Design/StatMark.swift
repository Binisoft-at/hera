import SwiftUI
import HeraCore

/// The short sign before a number: "Ø", "max" or a symbol. Grey, only "usual" is green like the band it stands for. VoiceOver says the word.
struct StatMark: View {
    let sign: StatSign

    var body: some View {
        sign.inline
            .foregroundStyle(sign == .usual ? Palette.better : Palette.label)
            .accessibilityLabel(sign.spoken)
    }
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
