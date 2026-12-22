import Foundation
import HeraBase

/// Everything the app saves of this module: the content of the files and the programs that are running.
public struct PlanStore: Codable, Hashable, Sendable {
    public var content: HeraFile
    public var runs: [ProgramRun]

    public init(content: HeraFile = HeraFile(), runs: [ProgramRun] = []) {
        self.content = content
        self.runs = runs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        content = c.value(.content, HeraFile())
        runs = c.list(.runs)
    }

    /// The run to show for a program: the one that goes on, otherwise the latest.
    public func run(of program: Program) -> ProgramRun? {
        let own = runs.filter { $0.program.lowercased() == program.key.lowercased() }
        return own.last { $0.ended == nil } ?? own.max { $0.start < $1.start }
    }
}

/// Saved data with a version. Reading never fails because of one unknown field or a broken entry, and it says what was left out.
public enum PlanArchive {
    /// Raise it when old versions of the app would misread the data, not for new optional fields.
    public static let version = 1

    public enum Failure: Error, Equatable { case notReadable }

    public struct Reading<Content> {
        public var content: Content
        public var version: Int
        /// Written by a newer Hera. Saving over it would lose what this version doesn't know.
        public var isNewer: Bool { version > PlanArchive.version }
        /// Paths of everything that could not be taken over, for example "content.programs.0.items.3". Empty = nothing was lost.
        public var lost: [String]
    }

    private struct Envelope<Content: Codable>: Codable {
        var version: Int
        var content: Content
    }

    public static func encode<Content: Codable>(_ content: Content) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Envelope(version: version, content: content))
    }

    public static func decode<Content: Codable>(_ type: Content.Type, from data: Data) throws -> Reading<Content> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let envelope = try? decoder.decode(Envelope<Content>.self, from: data) else { throw Failure.notReadable }
        return Reading(content: envelope.content, version: envelope.version, lost: lost(data, envelope))
    }

    /// Compares what was in the data with what the read content writes again.
    private static func lost<Content: Codable>(_ data: Data, _ envelope: Envelope<Content>) -> [String] {
        guard let again = try? encode(envelope.content), let before = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let after = try? JSONSerialization.jsonObject(with: again) as? [String: Any] else { return [] }
        var result: [String] = []
        compare(before["content"], after["content"], "content", &result)
        return result.sorted()
    }

    /// At most this many paths; the message to the person only needs the first few.
    private static let most = 100

    private static func compare(_ before: Any?, _ after: Any?, _ path: String, _ result: inout [String]) {
        guard result.count < most, let before, !(before is NSNull) else { return }
        guard let after else { result.append(path); return }
        if let old = before as? [String: Any] {
            guard let new = after as? [String: Any] else { result.append(path); return }
            for (key, value) in old { compare(value, new[key], path + "." + key, &result) }
        } else if let old = before as? [Any] {
            guard let new = after as? [Any] else { result.append(path); return }
            // When an element was left out, the others are found by their identity, not by their position.
            var rest = Array(new.enumerated())
            for (index, element) in old.enumerated() {
                let own = "\(path).\(index)"
                if old.count == new.count { compare(element, new[index], own, &result); continue }
                let identity = fingerprint(element)
                guard let match = rest.firstIndex(where: { fingerprint($0.element) == identity }) else {
                    if result.count < most { result.append(own) }
                    continue
                }
                compare(element, rest.remove(at: match).element, own, &result)
            }
        }
    }

    /// The identity of a list element: its key when it has one, otherwise the whole of it.
    private static func fingerprint(_ value: Any) -> String {
        if let object = value as? [String: Any], let key = object["key"] as? String { return key }
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

extension PlanArchive.Reading: Sendable where Content: Sendable {}
