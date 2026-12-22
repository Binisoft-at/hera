import Foundation

/// The muscle groups George tracks. Same names and time constants, so both apps show the same freshness.
public enum MuscleGroup: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case chest, shoulders, biceps, triceps, forearms
    case abs, obliques
    case traps, upperBack, lats, lowerBack
    case glutes, hipFlexors, quads, hamstrings, adductors, abductors, calves
    case neck

    public var id: String { rawValue }

    public static func < (a: MuscleGroup, b: MuscleGroup) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }

    public var title: String {
        switch self {
        case .chest: tr("Chest", "Brust")
        case .shoulders: tr("Shoulders", "Schultern")
        case .biceps: tr("Biceps", "Bizeps")
        case .triceps: tr("Triceps", "Trizeps")
        case .forearms: tr("Forearms", "Unterarme")
        case .abs: tr("Abs", "Bauch")
        case .obliques: tr("Obliques", "Seitliche Bauchmuskeln")
        case .traps: tr("Traps", "Nacken-Schulter")
        case .upperBack: tr("Upper back", "Oberer Rücken")
        case .lats: tr("Lats", "Latissimus")
        case .lowerBack: tr("Lower back", "Unterer Rücken")
        case .glutes: tr("Glutes", "Gesäß")
        case .hipFlexors: tr("Hip flexors", "Hüftbeuger")
        case .quads: tr("Quads", "Oberschenkel vorne")
        case .hamstrings: tr("Hamstrings", "Oberschenkel hinten")
        case .adductors: tr("Adductors", "Adduktoren")
        case .abductors: tr("Abductors", "Abduktoren")
        case .calves: tr("Calves", "Waden")
        case .neck: tr("Neck", "Hals")
        }
    }
}

/// How much one set of an exercise counts for a muscle (1 = main mover, 0.5 = helper).
public struct MuscleShare: Codable, Hashable, Sendable {
    public var muscle: MuscleGroup
    public var share: Double

    public init(_ muscle: MuscleGroup, _ share: Double) {
        self.muscle = muscle
        self.share = share
    }
}

/// A finished gym session, from George's file in the App Group or from his CSV export.
public struct StrengthSession: Codable, Equatable, Identifiable, Sendable {
    public enum SetKind: String, Codable, Sendable { case warmup, working, drop, failure }

    public struct SetEntry: Codable, Equatable, Sendable {
        public var exercise: String
        public var kind: SetKind
        public var reps: Int?
        public var weightKg: Double?
        /// Rate of perceived exertion, 1…10.
        public var rpe: Double?
        /// Reps in reserve.
        public var rir: Double?
        public var muscles: [MuscleShare]
        public var doneAt: Date?
        /// True for stretching, yoga and mobility, which load the muscles far less.
        public var isLight: Bool

        public init(exercise: String, kind: SetKind = .working, reps: Int? = nil, weightKg: Double? = nil,
                    rpe: Double? = nil, rir: Double? = nil, muscles: [MuscleShare] = [], doneAt: Date? = nil,
                    isLight: Bool = false) {
            self.exercise = exercise
            self.kind = kind
            self.reps = reps
            self.weightKg = weightKg
            self.rpe = rpe
            self.rir = rir
            self.muscles = muscles
            self.doneAt = doneAt
            self.isLight = isLight
        }
    }

    public var id: UUID
    public var title: String
    public var start: Date
    public var end: Date
    /// Session effort 1…10.
    public var effort: Double?
    public var sets: [SetEntry]

    public init(id: UUID = UUID(), title: String, start: Date, end: Date, effort: Double? = nil, sets: [SetEntry]) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.effort = effort
        self.sets = sets
    }
}
