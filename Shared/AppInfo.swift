import Foundation
import HeraCore

/// Names used in texts and file paths. Identifiers live in Config/Base.xcconfig, not here.
enum AppInfo {
    static let name = "Hera"
    /// What the app keeps, in the person's words.
    static var dataNoun: String { tr("entries", "Einträge") }
}
