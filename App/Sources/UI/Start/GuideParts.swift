import SwiftUI
import HeraCore

// Building blocks of the guide's pages: a heading with a paragraph, a tip, and the sources.

struct GuideParagraph: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Palette.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Several paragraphs in one card.
struct GuideText: View {
    let parts: [(title: String, text: String)]

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.large) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    if index > 0 { Hairline() }
                    GuideParagraph(title: part.title, text: part.text)
                }
            }
        }
    }
}

/// Tips or steps with their symbols in one card.
struct GuideTips: View {
    let title: String
    var detail: String?
    let tips: [GuideTip]
    var tint: Color = Palette.info
    var isNumbered = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title, detail: detail)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ForEach(Array(tips.enumerated()), id: \.offset) { index, tip in
                        if isNumbered { StartStep(number: index + 1, title: tip.title.text, text: tip.text.text) } else { GuideTipRow(tip: tip, tint: tint) }
                    }
                }
            }
        }
    }
}

struct GuideTipRow: View {
    let tip: GuideTip
    var tint: Color = Palette.info

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: tip.symbol, tint: tint, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(tip.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text(tip.text.text).font(.subheadline).foregroundStyle(Palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Where the texts come from. The links open in the browser.
struct GuideSourcesCard: View {
    let sources: [GuideSource]

    var body: some View {
        if !sources.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(GuideHeading.sources.title)
                StartList(items: sources, inset: Space.large) { source in GuideSourceRow(source: source) }
            }
        }
    }
}

struct GuideSourceRow: View {
    let source: GuideSource

    var body: some View {
        if let url = source.url {
            Link(destination: url) {
                HStack(spacing: Space.medium) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(source.title.text).font(.subheadline).foregroundStyle(Palette.text)
                        if let host = url.host() { Text(verbatim: host).font(.caption).foregroundStyle(Palette.label) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.accent).accessibilityHidden(true)
                }
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Opens in the browser", "Öffnet im Browser"))
        } else {
            Text(source.title.text).font(.subheadline).foregroundStyle(Palette.body).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
    }
}

/// Words with their range and meaning: "optimal, 67 to 100%".
struct GuideWords: View {
    let words: [StatusWord]

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    if index > 0 { Hairline() }
                    VStack(alignment: .leading, spacing: 4) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline) { name(word); Spacer(minLength: Space.small); range(word) }
                            VStack(alignment: .leading, spacing: 1) { name(word); range(word) }
                        }
                        Text(word.meaning.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func name(_ word: StatusWord) -> some View { Text(word.word.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text) }

    @ViewBuilder private func range(_ word: StatusWord) -> some View {
        if let range = word.range { Text(range.text).font(.footnote).monospacedDigit().foregroundStyle(Palette.label) }
    }
}
