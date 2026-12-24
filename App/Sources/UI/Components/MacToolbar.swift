import SwiftUI
#if os(macOS)
import AppKit
#endif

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

    /// For every sheet of the Mac, outside of its `NavigationStack`: the strip around its buttons has the colour of the page too. Both
    /// colours of SwiftUI end above that strip, so the window of the sheet gets it as well. The soft edge is one without a line. Not for the
    /// main window: there the colour of the window puts white behind the title.
    @ViewBuilder func sheetEdgeColour() -> some View {
        #if os(macOS)
        scrollEdgeEffectStyle(.soft, for: .bottom)
            .presentationBackground(Palette.background)
            .containerBackground(Palette.background, for: .window)
            .background { SheetWindowColour().accessibilityHidden(true) }
        #else
        self
        #endif
    }

    /// Behind the buttons at the end of a page: the page fades out above them, so that no text shines through between or below them.
    func barGround() -> some View {
        background { BarGround() }
    }
}

/// The colour of the page down to the edge of the screen, and a soft edge above it. The colour stands alone and the edge lies on top of it:
/// in a stack the two would end above the home indicator, and the page would show up again below the bar.
struct BarGround: View {
    var body: some View {
        Palette.background
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) {
                LinearGradient(colors: [Palette.background.opacity(0), Palette.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: Space.large)
                    .offset(y: -Space.large)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}

#if os(macOS)
/// Gives the window of a sheet the colour of the page. SwiftUI leaves it in the grey of the system.
private struct SheetWindowColour: NSViewRepresentable {
    final class Host: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            colourWindow()
        }

        /// The colour follows light and dark by itself.
        func colourWindow() { window?.backgroundColor = NSColor(Palette.background) }
    }

    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) { view.colourWindow() }
}
#endif
