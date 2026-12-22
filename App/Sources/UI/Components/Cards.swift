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

/// A heading above a group of cards, with an optional button at the end.
struct SectionTitle: View {
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, detail: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.label) }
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
        .padding(.horizontal, 4)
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
            .background(tint.opacity(0.14), in: .rect(cornerRadius: size * 0.3, style: .continuous))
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
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tint.opacity(0.13), in: .capsule)
    }
}

/// A row of choices that scrolls sideways. One is selected.
struct ChipRow<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var symbol: ((Item) -> String?)?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(items, id: \.self) { item in chip(item) }
                }
                .padding(.horizontal, Space.large)
            }
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, new in withAnimation(.snappy) { proxy.scrollTo(new, anchor: .center) } }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ item: Item) -> some View {
        let isSelected = item == selection
        return Button {
            withAnimation(.snappy) { selection = item }
        } label: {
            HStack(spacing: 5) {
                if let name = symbol?(item) { Image(systemName: name).imageScale(.small) }
                Text(title(item))
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Palette.card : Palette.body)
            .padding(.horizontal, 13)
            // Grows with large text; a fixed height would cut the letters.
            .padding(.vertical, 5)
            .frame(minHeight: 32)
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

    var body: some View {
        HStack(spacing: Space.medium) {
            if let symbol { SymbolBadge(symbol: symbol, tint: tint, size: 28) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline).foregroundStyle(Palette.body)
                if let note { Text(note).font(.caption).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.small)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

/// A reason behind a score: how it was, what is usual, and how much it added or took away.
struct DriverRow: View {
    let title: String
    let detail: String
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
                Text(detail).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.small)
            if isAvailable {
                HStack(spacing: 3) {
                    if plus != .onlyAdds { Image(systemName: arrow).imageScale(.small) }
                    Text(HeraFormat.signed(effect, decimals: abs(effect) < 1 && effect != 0 ? 1 : 0)).monospacedDigit()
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

    var body: some View {
        VStack(spacing: Space.medium) {
            if let hera, presence.showsFigure {
                BuddyFigure(mood: hera, size: 96)
            } else {
                Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Palette.label)
            }
            Text(title).font(.headline).foregroundStyle(Palette.text)
            Text(message).font(.subheadline).foregroundStyle(Palette.label).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.large)
    }
}

/// The page behind every screen: Hera's background and a readable width on the Mac and iPad.
struct HeraPage<Content: View>: View {
    var spacing: CGFloat = Space.medium
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, Space.page)
                .padding(.bottom, Space.section)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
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
