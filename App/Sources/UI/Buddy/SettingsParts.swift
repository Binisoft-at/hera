import SwiftUI
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The look of every settings page: grouped rows on Hera's background, dates in the app's language.
struct SettingsForm<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Group { content }
                #if os(iOS)
                .listRowBackground(Palette.card)
                #endif
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .settingsRoom()
        .environment(\.locale, HeraLanguage.locale)
        .navigationTitle(title)
        .inlineNavigationTitle()
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .numberPadDone()
    }
}

extension View {
    /// A number pad has no Return key, so "Done" stands above it.
    func numberPadDone() -> some View {
        #if os(iOS)
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done", "Fertig")) {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .fontWeight(.semibold)
            }
        }
        #else
        self
        #endif
    }

    /// Grouped rows start as far from the edge as Hera's cards, and their headings can be read as well as every other heading: the grey
    /// of the system is too light on this background. The Mac has its own measures for both.
    func settingsRoom() -> some View {
        #if os(iOS)
        contentMargins(.horizontal, Space.page, for: .scrollContent).headerProminence(.increased)
        #else
        self
        #endif
    }
}

extension DynamicTypeSize {
    /// A name and its value: next to each other, and below each other with very large text. Side by side, long words would break in the middle.
    var rowLayout: AnyLayout {
        isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: Space.small))
    }
}

extension Palette {
    /// A filled shape in a row of a form. On the Mac these rows are nearly as grey as `raised`, so it could not be seen there.
    static var raisedInRow: Color { PlatformInfo.isMac ? track : raised }
}

/// Symbol, title and what is set right now.
struct SettingsLabel: View {
    let title: String
    let symbol: String
    var tint: Color = Palette.accent
    var value: String?
    var note: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint, size: 30)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    words
                    if let value { Text(value).foregroundStyle(Palette.label) }
                }
            } else {
                words
                Spacer(minLength: Space.small)
                if let value { Text(value).foregroundStyle(Palette.label).multilineTextAlignment(.trailing) }
            }
        }
        .frame(minHeight: 34)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(Palette.text)
            if let note { Text(note).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// The words of a switch, a choice or a date, in the same colour as every other row. The system draws them in pure black.
struct SettingsTitle: View {
    let text: String

    @Environment(\.isEnabled) private var isEnabled

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(isEnabled ? Palette.text : Palette.label) }
}

/// The heading above a group of rows, in the colour of every other heading.
struct SettingsHeader: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(Palette.text) }
}

extension Section where Parent == SettingsHeader, Content: View, Footer == EmptyView {
    /// A group with that heading and nothing below it.
    init(heading: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { SettingsHeader(heading) })
    }
}

/// The words of a row that does something. The symbol stands in the same square as in the rows around it, so all words start at one edge.
struct SettingsActionLabel: View {
    let title: String
    let symbol: String
    var isDanger = false

    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: String, isDanger: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.isDanger = isDanger
    }

    var body: some View {
        #if os(macOS)
        // There the row is a push button, which brings its own measures.
        Label(title, systemImage: symbol)
        #else
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint, size: 30)
            Text(title).foregroundStyle(tint).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .contentShape(.rect)
        #endif
    }

    private var tint: Color {
        guard isEnabled else { return Palette.label }
        return isDanger ? Palette.danger : Palette.accent
    }
}

/// A value that is only shown, in a grey that can be read on the card.
struct SettingsValueRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(value).monospacedDigit().foregroundStyle(Palette.label).multilineTextAlignment(.trailing)
        } label: {
            Text(title).foregroundStyle(Palette.text)
        }
    }
}

/// A row that opens another place of the app instead of a page inside Settings.
struct SettingsPlaceRow: View {
    let label: SettingsLabel
    let action: () -> Void

    var body: some View {
        SettingsPlaceButton(action: action) {
            HStack(spacing: Space.small) {
                label
                // The same as the chevrons the system draws in the rows around it.
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(.trailing, 2).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
    }
}

/// Opens another place of the app. The settings of a Mac are a window of their own and the places belong to the main one, so that one
/// comes to the front. Otherwise nothing seems to happen.
struct SettingsPlaceButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    @Environment(AppModel.self) private var app
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        Button {
            action()
            #if os(macOS)
            // The settings of the tour are a sheet of the main window.
            if !app.isSandbox { showMainWindow() }
            #endif
        } label: { label }
            .buttonStyle(.plain)
    }

    #if os(macOS)
    /// `openWindow` alone would add a second main window next to the open one.
    private func showMainWindow() {
        let settings = NSApp.keyWindow
        guard let main = NSApp.windows.first(where: { $0 !== settings && !$0.isForNotes && $0.canBecomeMain && !$0.isSheet && ($0.isVisible || $0.isMiniaturized) }) else {
            return openWindow(id: "main")
        }
        if main.isMiniaturized { main.deminiaturize(nil) }
        main.makeKeyAndOrderFront(nil)
    }
    #endif
}

/// Takes a row away. The symbol stands at the edge, under the chevrons of the other rows.
struct SettingsRemoveButton: View {
    /// For VoiceOver: what goes.
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle").foregroundStyle(Palette.danger).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

/// Opens in place, with the grey chevron of the rows around it. The system draws this one in the text colour and ignores a tint.
struct QuietDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Button {
                withAnimation(.snappy) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: Space.small) {
                    configuration.label
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .padding(.trailing, 2)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? tr("open", "aufgeklappt") : tr("closed", "zugeklappt"))
            if configuration.isExpanded { configuration.content }
        }
    }
}

/// Small print under a group of rows.
struct SettingsFooter: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A number that can be left empty. Comma and point both work, and a value that can't be right isn't taken over.
struct SettingsNumberRow: View {
    let title: String
    var unit = ""
    let range: ClosedRange<Double>
    var decimals = 0
    /// What counts while the field is empty.
    var placeholder = "–"
    /// For a card, where no row of a form gives it room to hit.
    var minHeight: CGFloat = 0
    @Binding var value: Double?

    @State private var text = ""
    @State private var isWrong = false
    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled

    /// With very large text the number stands below its name, like the value in every other row.
    private var isStacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: isStacked ? .leading : .trailing, spacing: 4) {
            if isStacked { name }
            HStack(spacing: Space.small) {
                if !isStacked {
                    name
                    Spacer(minLength: Space.small)
                }
                field
                if showsUnit { Text(unit).foregroundStyle(Palette.label).accessibilityHidden(true) }
            }
            if isWrong { Text(limits).font(.footnote).foregroundStyle(Palette.worse) }
        }
        .padding(.vertical, isStacked && minHeight > 0 ? Space.small : 0)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { text = NumberInput.text(value, decimals: decimals) }
        .onChange(of: text) { _, new in if isFocused { take(new) } }
        .onChange(of: value) { _, new in if !isFocused { text = NumberInput.text(new, decimals: decimals) } }
        .onChange(of: isFocused) { _, focused in
            guard !focused else { return }
            isWrong = false
            text = NumberInput.text(value, decimals: decimals)
        }
        .animation(.snappy, value: isWrong)
    }

    /// "automatic bpm" is no value. The unit comes with the number, or with the cursor while there is room for both: with very large text
    /// it would break into single letters behind the long word.
    private var showsUnit: Bool { !unit.isEmpty && ((isFocused && !isStacked) || !text.isEmpty || !placeholder.contains(where: \.isLetter)) }

    private var name: some View { Text(title).foregroundStyle(Palette.text).accessibilityHidden(true) }

    private var field: some View {
        TextField(title, text: $text, prompt: Text(placeholder).foregroundStyle(Palette.axis))
            .labelsHidden()
            .textFieldStyle(.plain)
            // Grey on the Mac while the iPhone keeps the value, like everything else there that can't be changed.
            .foregroundStyle(isEnabled ? Palette.text : Palette.label)
            .multilineTextAlignment(isStacked ? .leading : .trailing)
            .monospacedDigit()
            .focused($isFocused)
            .frame(maxWidth: isStacked ? nil : 120)
            // Only as wide as the number, so the unit stays right behind it.
            .fixedSize(horizontal: isStacked, vertical: false)
            .accessibilityLabel(unit.isEmpty ? title : "\(title), \(unit)")
            #if os(iOS)
            .keyboardType(range.lowerBound < 0 ? .numbersAndPunctuation : .decimalPad)
            #endif
    }

    private var limits: String {
        let low = HeraFormat.number(range.lowerBound), high = HeraFormat.number(range.upperBound)
        return tr("Between \(low) and \(high)", "Zwischen \(low) und \(high)")
    }

    private func take(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            isWrong = false
            value = nil
            return
        }
        guard let number = NumberInput.read(text), range.contains(number) else {
            isWrong = true
            return
        }
        isWrong = false
        value = number
    }
}

/// A settings page that changes something about the person.
struct PersonForm<Content: View>: View {
    let title: String
    @ViewBuilder let content: (Binding<Person>) -> Content

    @Environment(AppModel.self) private var app

    var body: some View {
        PersonDraft { person in
            SettingsForm(title: title) {
                if app.health.isMirror {
                    Section { SettingsLabel(title: tr("Your iPhone keeps these. Change them there.", "Das verwaltet dein iPhone. Ändere es dort."), symbol: "iphone", tint: Palette.label) }
                }
                Group { content(person) }.disabled(app.health.isMirror)
            }
        }
    }
}

/// Changes to the person work on a copy and are saved a moment after the last one, because a new birthday or sleep plan means calculating
/// the whole history again.
struct PersonDraft<Content: View>: View {
    @ViewBuilder let content: (Binding<Person>) -> Content

    @Environment(AppModel.self) private var app
    @State private var draft: Person?
    @State private var base: Person?

    var body: some View {
        content(person).task(id: draft) {
            guard draft != nil else { return }
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear { save() }
    }

    private var person: Binding<Person> {
        Binding { draft ?? app.store.person } set: { new in
            if draft == nil { base = app.store.person }
            draft = new
        }
    }

    private func save() {
        guard let draft, let base else { return }
        self.draft = nil
        self.base = nil
        app.store.updatePerson { person in person.take(draft, since: base) }
    }
}
