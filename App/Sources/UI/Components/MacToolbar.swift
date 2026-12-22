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
}
