import SwiftUI

extension View {
    /// A menu among the buttons at the top. The Mac paints its symbol in the accent colour and puts an arrow next to it, although the
    /// buttons beside it have neither.
    @ViewBuilder func toolbarMenu() -> some View {
        #if os(macOS)
        menuIndicator(.hidden).tint(Color.primary)
        #else
        self
        #endif
    }

    /// For every page in a sheet of the Mac: the title stands on the colour of the page. Otherwise it stands on white.
    @ViewBuilder func sheetTitleColour() -> some View {
        #if os(macOS)
        toolbarBackground(Palette.background, for: .windowToolbar).toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        #else
        self
        #endif
    }

    /// For the pages of a tab. In the window their background reaches up behind the title by itself; in the sheet of the tour it doesn't.
    @ViewBuilder func titleColour(isInSheet: Bool) -> some View {
        #if os(macOS)
        if isInSheet { sheetTitleColour() } else { self }
        #else
        self
        #endif
    }

    /// For every sheet of the Mac, outside of its `NavigationStack`: the strip around its buttons has the colour of the page too. The first
    /// colour alone ends above that strip, the second one belongs to the window of the sheet, and the soft edge is one without a line. Not
    /// for the main window: there the colour of the window puts white behind the title.
    @ViewBuilder func sheetEdgeColour() -> some View {
        #if os(macOS)
        scrollEdgeEffectStyle(.soft, for: .bottom)
            .presentationBackground(Palette.background)
            .containerBackground(Palette.background, for: .window)
        #else
        self
        #endif
    }
}
