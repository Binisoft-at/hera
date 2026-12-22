import Accessibility
import SwiftUI
import BinisoftKit
import HeraCore

// Small parts shared by the pages for the first start, importing, the guide and the Binisoft apps.

extension ButtonBorderShape {
    /// Buttons have the corners of the small areas (docs/DESIGN.md).
    static var hera: ButtonBorderShape { .roundedRectangle(radius: Space.smallCorner) }
}

/// Badge, title and a sentence. The label of a link or button inside a card.
struct StartRow: View {
    let symbol: String
    var tint: Color = Palette.accent
    let title: String
    var detail: String?
    /// Long previews are cut; short sentences are never.
    var lines: Int?
    /// The symbol at the end; nil for rows that lead nowhere.
    var trailing: String? = "chevron.right"

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Palette.text)
                if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.label).lineLimit(lines) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: trailing == nil ? 0 : Space.small)
            if let trailing { Image(systemName: trailing).font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true) }
        }
        .padding(.vertical, Space.small)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Rows in one card with a thin line between them.
struct StartList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Where the text of a row starts, so that the line starts there too. 64 = after a badge.
    var inset: CGFloat = 64
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != items.first?.id { Hairline().padding(.leading, inset) }
                    row(item).padding(.horizontal, Space.large)
                }
            }
            .padding(.vertical, Space.small)
        }
    }
}

/// A card around a single row, with as much air above and below as a list has.
struct StartCard<Row: View>: View {
    @ViewBuilder let row: Row

    var body: some View {
        HeraCard(padding: 0) { row.padding(.horizontal, Space.large).padding(.vertical, Space.small) }
    }
}

/// A numbered instruction.
struct StartStep: View {
    let number: Int
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            Text(number, format: .number)
                .font(.subheadline.weight(.bold)).monospacedDigit()
                .foregroundStyle(Palette.text)
                .frame(minWidth: 28, minHeight: 28)
                .background(Palette.raised, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                if !text.isEmpty { Text(text).font(.subheadline).foregroundStyle(Palette.body) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 3)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Copies a text and says so on the button itself: messages at the bottom are hidden behind a sheet.
struct StartCopyButton: View {
    let title: String
    var isProminent = false
    let text: () -> String
    @State private var copies = 0
    @State private var isDone = false

    var body: some View {
        button
            .buttonStyle(HeraButtonStyle(isMain: isProminent))
            .controlSize(.large)
            .sensoryFeedback(.success, trigger: copies)
            .task(id: copies) {
                guard copies > 0 else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { isDone = false }
            }
    }

    private var button: some View {
        Button {
            Clipboard.copy(text())
            copies += 1
            withAnimation(.snappy) { isDone = true }
            AccessibilityNotification.Announcement(tr("Copied", "Kopiert")).post()
        } label: {
            Label(isDone ? tr("Copied", "Kopiert") : title, systemImage: isDone ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity)
        }
    }
}

/// A calm paragraph.
struct StartText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Date {
    /// "today, 14:05", "yesterday, 9:12", "3 May 2026, 18:40".
    var startText: String {
        let day = DayKey(self), today = DayKey(Date())
        let name = day == today ? tr("today", "heute") : day == today - 1 ? tr("yesterday", "gestern") : HeraFormat.day(day, withYear: day.year != today.year)
        return name + ", " + ClockTime(self).text
    }
}
