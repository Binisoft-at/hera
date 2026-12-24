import SwiftUI
import HeraCore

/// A plain card for content. Glass is kept for things that float (tab bar, ask bar, close buttons).
struct HeraCard<Content: View>: View {
    var padding: CGFloat = Space.large
    var corner: CGFloat = Space.corner
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: corner, style: .continuous))
    }
}

/// A card for rows: its words start where they do in every other card. Rows bring room of their own, so there is less above and below.
struct RowCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HeraCard(padding: 0) {
            content.padding(.horizontal, Space.large).padding(.vertical, Space.medium)
        }
    }
}

/// A heading above a group of cards, with an optional button at the end.
struct SectionTitle: View {
    let title: String
    var detail: String?
    /// The detail for VoiceOver, where its signs alone wouldn't do.
    var spokenDetail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, detail: String? = nil, spokenDetail: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.spokenDetail = spokenDetail
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            // "2/6" belongs to the title. Words stand below it.
            let layout = (detail?.count ?? 0) <= 5 ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.small)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            layout {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                if let detail { ShortText(detail, spoken: spokenDetail).font(.footnote).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.medium)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    // Easy to hit, but not taller than the title: otherwise the gap to the card is larger than without a button.
                    .padding(.vertical, -11)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// A soft area in the colour of the words or the symbol on it. It always lies on the colour of a card, whatever is behind: mixed with
    /// the page or with Hera's card, some of the colours would be too weak to read. On this mix the weakest one still has 4.55 : 1.
    func softTint(_ tint: Color, in shape: some Shape) -> some View {
        background(tint.opacity(0.12), in: shape).background(Palette.card, in: shape)
    }
}

/// Symbol in a soft, tinted square. Used in every list row.
struct SymbolBadge: View {
    let symbol: String
    var tint: Color = Palette.accent
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .softTint(tint, in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A short word in a capsule, with a symbol so colour isn't the only signal.
struct Pill: View {
    let text: String
    var symbol: String?
    var tint: Color = Palette.label

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            ShortText(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, Space.small)
        .padding(.vertical, 4)
        .softTint(tint, in: .capsule)
    }
}

/// A row of choices that scrolls sideways. One is selected. It has a margin of 16 of its own: with a negative padding of 16 its first chip
/// lines up with the cards of the page.
struct ChipRow<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var symbol: ((Item) -> String?)?
    /// For VoiceOver, when the title is a short form.
    var spoken: ((Item) -> String)?

    /// The chip in the middle. A position keeps its place while the page is still being laid out, a single `scrollTo` doesn't.
    @State private var middle: Item?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.small) {
                ForEach(items, id: \.self) { item in chip(item) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, Space.large)
        }
        .scrollIndicators(.never)
        .scrollPosition(id: $middle, anchor: .center)
        .onAppear { middle = selection }
        .onChange(of: selection) { _, new in withAnimation(.snappy) { middle = new } }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ item: Item) -> some View {
        let isSelected = item == selection
        return Button {
            withAnimation(.snappy) { selection = item }
        } label: {
            HStack(spacing: 4) {
                if let name = symbol?(item) { Image(systemName: name).imageScale(.small) }
                ShortText(title(item), spoken: spoken?(item) ?? title(item))
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Palette.card : Palette.body)
            .padding(.horizontal, Space.medium)
            // Grows with large text; a fixed height would cut the letters.
            .padding(.vertical, 4)
            .frame(minHeight: 36)
            .background(isSelected ? AnyShapeStyle(Palette.text) : AnyShapeStyle(Palette.raised), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(item)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Label on the left, value on the right.
struct ValueRow: View {
    let title: String
    let value: String
    var symbol: String?
    var tint: Color = Palette.label
    var note: String?
    /// For VoiceOver, where a short form would lose its words.
    var spokenTitle: String?
    var spokenNote: String?

    var body: some View {
        HStack(spacing: Space.medium) {
            if let symbol { SymbolBadge(symbol: symbol, tint: tint, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                ShortText(title, spoken: spokenTitle ?? title).font(.subheadline).foregroundStyle(Palette.body)
                if let note { ShortText(note, spoken: spokenNote).font(.caption).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.small)
            ShortText(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

/// A reason behind a score: how it was, what is usual, and how much it added or took away.
struct DriverRow: View {
    let title: String
    let detail: Text
    let spokenDetail: String
    let symbol: String
    let tint: Color
    /// Points added (+) or taken away (−).
    let effect: Double
    var isAvailable = true
    /// What a plus means. More stress is no good news, and the parts of strain only add up.
    var plus = Plus.isBetter

    enum Plus { case isBetter, isWorse, onlyAdds }

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: isAvailable ? tint : Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                detail.font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true).accessibilityLabel(spokenDetail)
            }
            Spacer(minLength: Space.small)
            if isAvailable {
                HStack(spacing: 4) {
                    if plus != .onlyAdds { Image(systemName: arrow).imageScale(.small) }
                    // An arrow says the same as the sign.
                    Text(plus == .onlyAdds || isSmall ? amount : HeraFormat.withoutSign(amount)).monospacedDigit().accessibilityLabel(amount)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
            } else {
                Text(verbatim: "–").foregroundStyle(Palette.label)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var amount: String { HeraFormat.signed(effect, decimals: abs(effect) < 1 && effect != 0 ? 1 : 0) }
    private var isSmall: Bool { abs(effect) < 0.5 }
    private var arrow: String { isSmall ? "equal" : effect > 0 ? "arrow.up" : "arrow.down" }
    private var color: Color {
        if plus == .onlyAdds { return Palette.text }
        return isSmall ? Palette.label : (effect > 0) == (plus == .isBetter) ? Palette.better : Palette.worse
    }
}

/// A thin line between rows inside a card.
struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.hairline).frame(height: 1).accessibilityHidden(true) }
}

/// Says what is missing and what to do about it. Never an empty grey box.
struct EmptyHint: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    /// Hera instead of the symbol, for an empty page. Only where she isn't on the page already.
    var hera: BuddyMood?

    @Environment(\.buddyPresence) private var presence
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: Space.medium) {
            if let hera, presence.showsFigure {
                BuddyFigure(mood: hera, size: typeSize.isAccessibilitySize ? 64 : 96).buddyStandsHere()
            } else {
                Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
            VStack(spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Palette.text)
                Text(message).font(.subheadline).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.hera)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.large)
    }
}

extension EmptyHint {
    /// For a page that is empty as a whole: Hera stands above the words. The symbol is there when she is switched to "Quiet".
    init(hera: BuddyMood, symbol: String, title: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.init(symbol: symbol, title: title, message: message, actionTitle: actionTitle, action: action, hera: hera)
    }
}

/// The page behind every screen: Hera's background and a readable width on the Mac and iPad.
struct HeraPage<Content: View>: View {
    var spacing: CGFloat = Space.medium
    /// Room above the first card in a window of the Mac. The iPhone has its large title there, the Mac only the toolbar.
    var topOnMac: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                #if os(macOS)
                .padding(.top, topOnMac)
                #endif
                .padding(.horizontal, Space.page)
                .padding(.bottom, Space.section)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
        .respectsReduceMotion()
        .background(Palette.background.ignoresSafeArea())
    }
}

extension View {
    /// Tapping a card presses it in a little, like a real button.
    func pressable() -> some View { buttonStyle(PressableStyle()) }
}

private struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect(cornerRadius: Space.corner))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}
