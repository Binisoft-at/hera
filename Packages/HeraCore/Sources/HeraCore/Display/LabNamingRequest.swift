import Foundation
import HeraBuddy
import HeraLabs

extension ClaudeRequest {
    /// Asks which tests these names mean. The answer is a list of ids from Hera's own list, and `LabResult.assigned` checks each of them.
    public static func labNames(_ questions: [LabNameQuestion], library: LabLibrary, model: ClaudeModel) -> ClaudeRequest {
        ClaudeRequest(model: model, system: LabNaming.instructions + "\n\nThe list, one entry per line as id: names [sample, unit]\n" + LabNaming.list(library),
                      messages: [["role": "user", "content": [["type": "text", "text": .string(LabNaming.prompt(questions))]]]],
                      effort: .low, format: labNamesSchema, maxTokens: 8_000)
    }

    /// The ids are checked afterwards: a list of 400 allowed words is too long for a schema.
    static let labNamesSchema: JSONValue = [
        "type": "object", "additionalProperties": false, "required": ["matches"],
        "properties": ["matches": ["type": "array", "items": [
            "type": "object", "additionalProperties": false, "required": ["test", "marker"],
            "properties": ["test": ["type": "integer", "description": "The number of the test"],
                           "marker": ["type": "string", "description": "The id from the list, or none"]],
        ]]],
    ]
}
