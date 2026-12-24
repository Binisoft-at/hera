import Foundation

/// Was Hera here before she was made for everybody? Then nothing changes by itself.
enum InstallAge {
    static func settle(_ defaults: UserDefaults = .standard) {}
    static var isNew: Bool { false }
}
