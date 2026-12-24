import Foundation

/// The country set on the device. Decides phone numbers and small habits, never calculations.
public enum HeraRegion {
    nonisolated(unsafe) private static var setting: String?

    /// For tests: `HeraRegion.$forced.withValue("US") { … }`. "ZZ" is an unknown country.
    @TaskLocal public static var forced: String?

    /// ISO code in capitals. nil until `follow()` ran, and when the device has no country.
    public static var current: String? { forced ?? setting }

    /// Every app and widget calls it once at launch, before it makes a text.
    public static func follow(_ locale: Locale = .current) { setting = locale.region?.identifier.uppercased() }

    public static func isOne(of codes: String...) -> Bool { current.map(codes.contains) ?? false }
}
