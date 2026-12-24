import Foundation
import HeraBase
import HeraPrograms

public struct HealthStepContext: Sendable {
    public var goals: [GoalPlan]
    public var runningPrograms: Set<String>
    public var interests: Set<StandingPartID>
    public var choices: HealthChoices
    public var isPausing: Bool
    public var isPregnant: Bool
    public var isUrgent: Bool
    public var needsKindWords: Bool

    public init(goals: [GoalPlan] = [], runningPrograms: Set<String> = [], interests: Set<StandingPartID> = [], choices: HealthChoices = HealthChoices(),
                isPausing: Bool = false, isPregnant: Bool = false, isUrgent: Bool = false, needsKindWords: Bool = false) {
        self.goals = goals
        self.runningPrograms = runningPrograms
        self.interests = interests
        self.choices = choices
        self.isPausing = isPausing
        self.isPregnant = isPregnant
        self.isUrgent = isUrgent
        self.needsKindWords = needsKindWords
    }
}

public enum HealthSteps {
    /// 0…3 suggestions, the best first.
    public static func next(_ standing: HealthStanding, inputs: HealthInputs, context: HealthStepContext) -> [HealthStep] { [] }
}
