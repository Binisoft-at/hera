import Foundation
import HeraBase

/// A tool a model may ask for. One description gives the JSON schema and the check of what comes back.
public struct ToolSpec: Equatable, Sendable {
    public var name: String
    /// For the model: what it does and when to use it.
    public var description: String
    public var parameters: [ToolParameter]

    public init(name: String, description: String, parameters: [ToolParameter]) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }

    public var schema: JSONValue { ToolParameter.Kind.object(parameters).schema }

    /// Streamed tool inputs arrive unchecked, so every input is checked here before it is used.
    public func check(_ input: JSONValue) throws {
        try ToolParameter.Kind.object(parameters).check(input, path: "")
    }
}

public struct ToolParameter: Equatable, Sendable {
    public indirect enum Kind: Equatable, Sendable {
        case text
        case integer
        case number
        case flag
        case choice([String])
        case list(Kind)
        case object([ToolParameter])
    }

    public var name: String
    public var kind: Kind
    public var description: String
    /// The model may answer null. All parameters are always present, as strict schemas want it.
    public var mayBeNull: Bool

    public init(_ name: String, _ kind: Kind, _ description: String, mayBeNull: Bool = false) {
        self.name = name
        self.kind = kind
        self.description = description
        self.mayBeNull = mayBeNull
    }

    var schema: JSONValue {
        var result = kind.schema.object ?? [:]
        if mayBeNull {
            if case .string(let type)? = result["type"], result["enum"] == nil, result["properties"] == nil {
                result["type"] = [.string(type), "null"]
            } else {
                // An enum has no null in its list, so the two are offered side by side.
                result = ["anyOf": [.object(result), ["type": "null"]]]
            }
        }
        result["description"] = .string(description)
        return .object(result)
    }
}

extension ToolParameter.Kind {
    var schema: JSONValue {
        switch self {
        case .text: return ["type": "string"]
        case .integer: return ["type": "integer"]
        case .number: return ["type": "number"]
        case .flag: return ["type": "boolean"]
        case .choice(let values): return ["type": "string", "enum": .array(values.map(JSONValue.string))]
        case .list(let kind): return ["type": "array", "items": kind.schema]
        case .object(let parameters):
            return ["type": "object",
                    "properties": .object(Dictionary(parameters.map { ($0.name, $0.schema) }, uniquingKeysWith: { $1 })),
                    "required": .array(parameters.map { .string($0.name) }),
                    "additionalProperties": false]
        }
    }

    func check(_ value: JSONValue, path: String) throws {
        func wrong(_ expected: String) -> ToolInputError { ToolInputError("\(path.isEmpty ? "input" : path) must be \(expected)") }
        switch self {
        case .text: guard value.string != nil else { throw wrong("a string") }
        case .integer: guard value.int != nil else { throw wrong("an integer") }
        case .number: guard value.double != nil else { throw wrong("a number") }
        case .flag: guard value.bool != nil else { throw wrong("true or false") }
        case .choice(let values):
            guard let text = value.string, values.contains(text) else {
                throw wrong(values.count <= 12 ? "one of: \(values.joined(separator: ", "))" : "one of the listed values")
            }
        case .list(let kind):
            guard let items = value.array else { throw wrong("a list") }
            for (index, item) in items.enumerated() { try kind.check(item, path: "\(path)[\(index)]") }
        case .object(let parameters):
            guard let object = value.object else { throw wrong("an object") }
            for parameter in parameters {
                let inner = path.isEmpty ? parameter.name : "\(path).\(parameter.name)"
                let item = object[parameter.name] ?? .null
                if item.isNull {
                    guard parameter.mayBeNull else { throw ToolInputError("\(inner) is missing") }
                } else {
                    try parameter.kind.check(item, path: inner)
                }
            }
        }
    }
}

/// Sent back to the model, so it can correct itself. In English like all model texts.
public struct ToolInputError: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// A tool the model asked for, not yet checked.
public struct ToolCall: Equatable, Sendable {
    public var id: String
    public var name: String
    public var input: JSONValue
    /// The raw text, when it was no valid JSON.
    public var unreadableInput: String?

    public init(id: String, name: String, input: JSONValue, unreadableInput: String? = nil) {
        self.id = id
        self.name = name
        self.input = input
        self.unreadableInput = unreadableInput
    }
}

public struct ToolResult: Equatable, Sendable {
    /// The only text that says a change was carried out.
    static let doneText = "Done. The owner confirmed it."

    public var callID: String
    public var text: String
    public var isError: Bool

    public init(callID: String, text: String, isError: Bool = false) {
        self.callID = callID
        self.text = text
        self.isError = isError
    }
}

/// A change a model would like to make. It can be shown, but not carried out: the function in the app that
/// writes takes a `ConfirmedChange`, and only the owner's tap makes one.
public struct ProposedChange<Change: Equatable & Sendable>: Equatable, Sendable {
    public let callID: String
    public let change: Change

    init(callID: String, change: Change) {
        self.callID = callID
        self.change = change
    }

    /// Call this only from the button the owner taps. `change` may be the version they edited in the preview.
    public func confirmedByOwner(_ edited: Change? = nil) -> ConfirmedChange<Change> {
        ConfirmedChange(callID: callID, change: edited ?? change)
    }

    /// What the model is told after a no.
    public var declined: ToolResult {
        ToolResult(callID: callID, text: "The owner said no. Don't ask again unless they bring it up.")
    }
}

public struct ConfirmedChange<Change: Equatable & Sendable>: Equatable, Sendable {
    public let callID: String
    public let change: Change

    fileprivate init(callID: String, change: Change) {
        self.callID = callID
        self.change = change
    }

    public var done: ToolResult { ToolResult(callID: callID, text: ToolResult.doneText) }
    public func failed(_ reason: String) -> ToolResult { ToolResult(callID: callID, text: reason, isError: true) }
}
