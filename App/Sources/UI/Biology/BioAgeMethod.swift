import SwiftUI
import HeraCore

/// How the number is made, in the words of the guide. Closed at first, because most people come for the number.
struct BioAgeMethod: View {
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(GuideHeading.howItIsCalculated.title)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    paragraph(BioTexts.meaning)
                    if let guide = ScoreGuide.guide(for: .biologicalAge) {
                        ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in tip(step, number: index + 1) }
                        if isOpen { rest(guide).transition(.opacity) }
                        toggle
                    }
                }
            }
            Text(BioTexts.limits).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                // The page goes on below with a new heading.
                .padding(.bottom, Space.medium)
        }
    }

    private var toggle: some View {
        Button { withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() } } label: {
            Text(isOpen ? tr("Show less", "Weniger zeigen") : tr("More about the method", "Mehr zur Methode"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func tip(_ tip: GuideTip, number: Int?) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: tip.symbol, tint: number == nil ? Palette.label : Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(number.map { "\($0). \(tip.title.text)" } ?? tip.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                WholeText { Text(tip.text.text).font(.subheadline).foregroundStyle(Palette.body) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func rest(_ guide: ScoreGuide) -> some View {
        VStack(alignment: .leading, spacing: Space.large) {
            Hairline()
            VStack(alignment: .leading, spacing: Space.small) {
                heading(tr("What counts", "Was mitzählt"))
                ForEach(guide.parts) { part in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Text(part.text.text).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            heading(GuideHeading.notIncluded.title)
            ForEach(guide.notIncluded) { item in tip(item, number: nil) }
            VStack(alignment: .leading, spacing: 4) {
                heading(tr("An example", "Ein Beispiel"))
                paragraph(guide.example.text)
            }
            VStack(alignment: .leading, spacing: 4) {
                heading(GuideHeading.otherApps.title)
                paragraph(BioTexts.differsFromOtherApps)
            }
            Text(guide.versionText).font(.caption).foregroundStyle(Palette.label)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
    }

    private func paragraph(_ text: String) -> some View {
        WholeText { Text(text).font(.subheadline).foregroundStyle(Palette.body) }.fixedSize(horizontal: false, vertical: true)
    }
}

/// Keeps the last line of a long text. When the widest line ends in a hyphen, a text can say it is narrower than it is; drawn that
/// narrow it needs one line more than it asked for and ends in "…". So it is asked again with the width it named until the height holds.
private struct WholeText: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { settled($0, width: proposal.width) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        text.place(at: bounds.origin, proposal: ProposedViewSize(settled(text, width: proposal.width ?? bounds.width)))
    }

    private func settled(_ text: LayoutSubview, width: CGFloat?) -> CGSize {
        var size = text.sizeThatFits(ProposedViewSize(width: width, height: nil))
        for _ in 0..<4 {
            let again = text.sizeThatFits(ProposedViewSize(width: size.width, height: nil))
            guard again.height > size.height else { break }
            size = again
        }
        return size
    }
}
