import BinisoftKitCore
import Foundation
import HeraBase
import HeraPrograms

/// George's training log as a CSV file ("one row per set"), read into Hera's gym sessions. The same file read twice gives the same
/// sessions with the same ids, so a second import updates instead of adding.
public enum StrengthFile {
    public struct Reading: Equatable, Sendable {
        /// Oldest first.
        public var sessions: [StrengthSession] = []
        /// Runs, tennis and the like. They come from Apple Health and aren't taken twice.
        public var otherActivities = 0
        /// Sets that were planned but not done.
        public var leftOutSets = 0
        /// Lines without a day that can be read, 1 = first line.
        public var unreadableLines: [Int] = []
        /// Exercises whose name doesn't tell the muscles. Their sets count for Strain, not for a muscle.
        public var unknownExercises: [String] = []

        public init() {}
    }

    /// True when the first line is the header of a training log. A Hera file has a column `type` and no column `exercise`.
    public static func matches(_ text: String) -> Bool {
        let start = text.prefix(4_000).split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
        guard let start else { return false }
        let header = Set((CSV.parse(String(start)).first ?? []).map { $0.lowercased() })
        return header.isSuperset(of: ["date", "session", "exercise"]) && !header.isDisjoint(with: ["reps", "weight", "duration"])
    }

    public static func read(_ text: String, timeZone: TimeZone = .current) -> Reading {
        var reading = Reading()
        var order: [String] = [], groups: [String: [[String: String]]] = [:]
        for (index, row) in CSV.records(text).rows.enumerated() {
            guard row.values.contains(where: { !$0.isEmpty }) else { continue }
            guard DayKey(String((row["date"] ?? "").prefix(10))) != nil else { reading.unreadableLines.append(index + 2); continue }
            let key = [row["date"] ?? "", row["started_at"] ?? "", row["session"] ?? ""].joined(separator: "\u{1F}")
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }
        var unknown: Set<String> = []
        for key in order {
            guard let rows = groups[key], let session = session(rows, timeZone: timeZone, into: &reading, unknown: &unknown) else { continue }
            reading.sessions.append(session)
        }
        reading.sessions.sort { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        reading.unknownExercises = unknown.sorted()
        return reading
    }

    private static func session(_ rows: [[String: String]], timeZone: TimeZone, into reading: inout Reading, unknown: inout Set<String>) -> StrengthSession? {
        guard let first = rows.first, let day = DayKey(String((first["date"] ?? "").prefix(10))) else { return nil }
        func text(_ column: String, _ row: [String: String]) -> String { row[column] ?? "" }
        let isLightKind = light.contains { text("type", first).lowercased().contains($0) }
        var sets: [StrengthSession.SetEntry] = []
        for row in rows {
            let exercise = text("exercise", row)
            // The cardio part of a workout is a workout of its own in Apple Health.
            guard !exercise.isEmpty, text("part", row).lowercased() != "cardio" else { continue }
            let done = text("done", row).lowercased(), outcome = text("outcome", row).lowercased()
            guard !["no", "nein", "false", "0"].contains(done), outcome != "skipped" else { reading.leftOutSets += 1; continue }
            let muscles = MuscleWords.muscles(of: exercise)
            if muscles.isEmpty { unknown.insert(exercise) }
            let isPounds = text("unit", row).lowercased().hasPrefix("lb")
            sets.append(.init(exercise: exercise, kind: StrengthSession.SetKind(rawValue: text("set_type", row).lowercased()) ?? .working,
                              reps: number(text("reps", row)).flatMap { (1...1_000).contains($0) ? Int($0) : nil },
                              weightKg: number(text("weight", row)).flatMap { value in
                                  let kilograms = isPounds ? value * 0.45359237 : value
                                  return kilograms > 0 && kilograms <= 1_000 ? (kilograms * 100).rounded() / 100 : nil
                              },
                              rpe: number(text("rpe", row)).flatMap { (1...10).contains($0) ? $0 : nil },
                              rir: number(text("rir", row)).flatMap { (0...20).contains($0) ? $0 : nil },
                              muscles: muscles, isLight: isLightKind || MuscleWords.isLight(exercise)))
        }
        guard !sets.isEmpty else {
            reading.otherActivities += 1
            return nil
        }
        let started = text("started_at", first), title = text("session", first)
        // Without a time the session stands at noon, where it can't slip to another day.
        let start = date(started, timeZone) ?? day.start(in: timeZone).addingTimeInterval(12 * 3_600)
        let minutes = number(text("duration_min", first)).flatMap { (1...720).contains($0) ? $0 : nil } ?? Double(max(1, sets.count)) * 3
        return StrengthSession(id: id([day.text, started, title]), title: title, start: start, end: start.addingTimeInterval(minutes * 60),
                               effort: number(text("effort", first)).flatMap { (1...10).contains($0) ? $0 : nil }, sets: sets)
    }

    /// Gym sessions in the columns of George's log, so that Hera, George and a spreadsheet can read them.
    public static func write(_ sessions: [StrengthSession], timeZone: TimeZone = .current) -> String {
        let header = ["date", "session", "type", "duration_min", "exercise", "set", "set_type", "done", "reps", "weight", "unit", "rpe", "rir", "started_at", "effort"]
        func plain(_ value: Double?) -> String {
            guard let value, value.isFinite else { return "" }
            return value == value.rounded() ? String(Int(value)) : String((value * 100).rounded() / 100)
        }
        let rows = sessions.sorted { $0.start < $1.start }.flatMap { session -> [[String]] in
            let day = DayKey(session.start, timeZone: timeZone)
            let minutes = Int((session.start.timeIntervalSince(day.start(in: timeZone)) / 60).rounded(.down))
            let started = day.text + "T" + ClockTime(minutes: min(1_439, max(0, minutes))).text
            let length = plain((session.end.timeIntervalSince(session.start) / 60).rounded())
            return session.sets.enumerated().map { index, entry in
                [day.text, session.title, entry.isLight ? "stretching" : "gym", length, entry.exercise, String(index + 1), entry.kind.rawValue, "yes",
                 entry.reps.map(String.init) ?? "", plain(entry.weightKg), entry.weightKg == nil ? "" : "kg", plain(entry.rpe), plain(entry.rir), started, plain(session.effort)]
            }
        }
        return CSV.write([header] + rows)
    }

    private static let light = ["stretch", "yoga", "mobility", "dehn", "beweglich"]

    /// "82.5" and "82,5".
    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil }
    }

    /// "2026-10-14T18:05" in the time of this device.
    private static func date(_ text: String, _ timeZone: TimeZone) -> Date? {
        let parts = text.split(whereSeparator: { $0 == "T" || $0 == " " })
        guard parts.count == 2, let day = DayKey(String(parts[0])), let time = ClockTime(String(parts[1].prefix(5))) else { return nil }
        return time.date(on: day, timeZone: timeZone)
    }

    /// The log has no ids. Day, time and name make one that stays the same.
    private static func id(_ parts: [String]) -> UUID {
        let hex = Array(StableHash.hex(["hera.strength"] + parts) + StableHash.hex(parts + ["hera.strength.2"]))
        let text = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(hex[$0]) }.joined(separator: "-")
        return UUID(uuidString: text) ?? UUID()
    }
}

/// Which muscles an exercise trains, from its English or German name. The first line that fits counts: 1 = main muscle, 0.5 = helps.
public enum MuscleWords {
    private struct Entry: Sendable {
        /// Each word can end with "+" and a second one that has to be there too.
        let words: [String]
        let muscles: [MuscleShare]

        init(_ words: [String], _ main: [MuscleGroup], _ helpers: [MuscleGroup] = []) {
            self.words = words
            muscles = main.map { MuscleShare($0, 1) } + helpers.map { MuscleShare($0, 0.5) }
        }
    }

    public static func muscles(of exercise: String) -> [MuscleShare] {
        let name = squeeze(exercise)
        return table.first { entry in entry.words.contains { fits($0, name) } }?.muscles ?? []
    }

    /// Stretching, yoga and mobility load the muscles far less.
    public static func isLight(_ exercise: String) -> Bool {
        let name = squeeze(exercise)
        return ["stretch", "yoga", " pose ", "mobility", "dehn", "foam roll", "smr", "faszien", "beweglichkeit"].contains { name.contains($0) }
    }

    private static func fits(_ word: String, _ name: String) -> Bool { word.split(separator: "+").allSatisfy { name.contains($0) } }

    /// Lower case, only letters and digits, a space at both ends so that " row " doesn't fit "throw".
    private static func squeeze(_ text: String) -> String {
        let plain = text.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "ß", with: "ss")
        return " " + plain.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }

    private static let table: [Entry] = [
        Entry(["leg curl", "hamstring curl", "reverse hyperextension", "nordic", "beinbeug", "beincurl", "glute ham"], [.hamstrings], [.calves]),
        Entry(["leg extension", "beinstreck", "sissy"], [.quads]),
        Entry(["calf", "calves", "waden", "soleus"], [.calves]),
        Entry(["adductor", "adduktor", "adduction", "groin", "copenhagen", "butterfly pose", "frog stretch"], [.adductors]),
        Entry(["abductor", "abduktor", "hip abduction", "lateral shuffle", "clamshell", "lateral walk", "monster walk", "fire hydrant"], [.abductors], [.glutes]),
        Entry(["hip flexor", "huftbeug", "psoas"], [.hipFlexors]),
        Entry(["press+neck", "military"], [.shoulders], [.triceps]),
        Entry(["pulldown+neck"], [.lats], [.biceps]),
        Entry(["neck", "nacken"], [.neck]),
        Entry(["romanian", "rumanisch", "stiff leg", "straight leg deadlift", "good morning", "hamstring"], [.hamstrings], [.glutes, .lowerBack]),
        Entry(["deadlift", "kreuzheb", "rack pull"], [.lowerBack], [.glutes, .hamstrings]),
        Entry(["hip thrust", "glute", "gesass", "hip lift", "hip extension", "huftheb", "beckenheb", "brucke", "glute bridge", " hip bridge", "pull through", "kettlebell+swing", "leg+kickback", "legged+kickback"], [.glutes], [.hamstrings]),
        Entry(["turkish get up"], [.shoulders], [.abs, .quads]),
        Entry(["leg press", "beinpress", "hack squat", "squat", "kniebeug", "wall sit", "wandsitz", "step up", "aufsteiger", "lunge", "ausfallschritt", "quads", "quadriceps", "thruster", "pistol", "knee extension"], [.quads], [.glutes]),
        Entry(["face pull", "rear delt", "rear lateral", "reverse fly", "reverse flye", "reverse butterfly", "butterfly reverse", "pull apart", "reverse pec"], [.upperBack], [.shoulders]),
        Entry(["shrug", "schulterheb", "farmer", "high pull"], [.traps], [.forearms]),
        Entry(["upright+ row ", "aufrechtes rudern"], [.shoulders], [.traps]),
        Entry(["wrist", "forearm", "unterarm+curl", "handgelenk", "gripper", "grip trainer", "finger curl", "pinch", "pronation", "supination", "radial deviation", "ulnar deviation"], [.forearms]),
        Entry(["tricep", "trizeps", "skull", "pushdown", "push down", "close grip+bench", "close grip+press", "close grip+push up", "enges bankdr", "jm press", "tate press"], [.triceps]),
        Entry([" dip ", " dips ", "barrenstutz"], [.triceps], [.chest, .shoulders]),
        Entry(["pull up", "pullup", "chin up", "chinup", " chin ", " chins ", "klimmz", "pulldown", "pull down", "latzug", "latziehen", " lat ", " lats ", "muscle up", "pullover", "rope climb"], [.lats], [.biceps]),
        Entry([" row ", " rows ", "rowing", "ruder", "rhomboid", "bench pull", "upper back", "middle back", "scapular"], [.upperBack], [.lats, .biceps]),
        Entry(["bicep", "bizeps", " curl ", " curls ", "hammercurl", "langhantelcurl", "kurzhantelcurl"], [.biceps], [.forearms]),
        Entry(["shoulder press", "schulterdr", "overhead press", "uberkopfdr", "military", "arnold", "push press", "landmine press", "handstand", "pike push"], [.shoulders], [.triceps]),
        Entry(["lateral raise", "side lateral", "seitheb", "front raise", "front+raise", "frontheb", " y raise", " w raise", " t raise", "dumbbell raise", "scaption", "iron cross", "halo", "deltoid", "shoulder", "schulter", "external rotation", "internal rotation", "cuban"], [.shoulders]),
        Entry(["bench press", "bankdr", "chest press", "brustpress", "push up", "pushup", "liegest", "press up", "incline+press", "decline+press", "floor press", "schragbank"], [.chest], [.triceps, .shoulders]),
        Entry(["chest", "brust", " fly ", " flys ", " flye ", " flyes ", " flies ", "fliegende", "butterfly", "pec deck", "crossover", "cross over", "cable cross", "pectoral", "svend"], [.chest], [.shoulders]),
        Entry(["oblique", "russian twist", "side plank", "seitstutz", "side bend", "seitbeuge", "woodchop", "wood chop", "pallof", "windmill", "twist", "rotation"], [.obliques], [.abs]),
        Entry(["crunch", "sit up", "situp", "plank", "unterarmstutz", "leg raise", "beinheb", "knee raise", "knieheb", "ab wheel", "ab roll", "rollout", "hollow", "dead bug", "v up", "jackknife", "flutter", "mountain climb", " ab ", " abs ", "bauch", "abdominal", "toes to bar", "l sit", "pull in", "hanging pike", "hip raise", "heel touch", "air bike", "elbow to knee", "side bridge", " slam "], [.abs], [.hipFlexors]),
        Entry(["back extension", "hyperextension", "ruckenstreck", "superman", "lower back", "bird dog", "atlas stone"], [.lowerBack], [.glutes]),
        Entry(["clean", "snatch", "umsetzen", "reissen", "jerk", "burpee", "sled", "jump", "sprung", " box ", "bound", " hop ", " hops ", "skip", "leap", "sprint", "yoke"], [.quads], [.glutes, .calves]),
        Entry([" throw ", " chain press "], [.chest], [.shoulders, .triceps]),
        Entry(["press", "drucken"], [.shoulders], [.triceps]),
    ]
}
