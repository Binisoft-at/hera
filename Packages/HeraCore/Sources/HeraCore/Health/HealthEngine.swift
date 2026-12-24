import Foundation
import HeraBase

/// The Health Score. Nothing is calculated yet: without a standing no page, face or fact shows anything.
public enum HealthEngine {
    public static let version = "health.v1"

    /// nil under 18 or without an age.
    public static func standing(on day: DayKey, _ inputs: HealthInputs) -> HealthStanding? { nil }
    public static func history(_ inputs: HealthInputs) -> HealthHistory { .empty }
    public static func changes(from old: HealthStanding, to new: HealthStanding) -> [StandingChange] { [] }
}
