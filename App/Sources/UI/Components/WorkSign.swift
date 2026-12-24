import SwiftUI
import HeraCore

/// The one place that says that something is going on. In the bar of every tab, on the Mac in the bar of the window.
struct WorkSignItem: ToolbarContent {
    let isShown: Bool

    var body: some ToolbarContent {
        if isShown { ToolbarItem(placement: .automatic) { EmptyView() } }
    }
}
