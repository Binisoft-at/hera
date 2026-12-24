import SwiftUI
import HeraCore

/// Decides when the sign in the bar is there. Quick work never shows it.
@MainActor
@Observable
final class WorkSignal {
    /// Of its own, so a page only redraws when the sign comes or goes and not with every percent.
    private(set) var isShown = false
    private(set) var shown: HeraWork?
    /// The popover is open. The sign waits for it.
    var isOpen = false

    func take(_ work: HeraWork?) {}
}

extension AppModel {
    /// What is going on right now. nil = nothing worth a sign.
    var work: HeraWork? { nil }
}
