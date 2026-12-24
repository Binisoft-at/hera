import Foundation
import HeraBase
import HeraBuddy
import HeraLabs
import Testing
@testable import HeraCore

@Suite("Names of lab tests for a model")
struct LabNamingTests {
    @Test("The request holds the names and never a result")
    func request() throws {
        let result = LabResult(markerId: nil, printedName: "Eisenlager", printedValue: "8765", value: 8_765, unit: "ng/ml", low: 30, high: 400)
        let request = ClaudeRequest.labNames(LabNaming.questions([result]), library: .shared, model: ClaudeModel(id: "model-a", efforts: [.low], takesSchemas: true))
        let text = String(decoding: try request.bodyData(), as: UTF8.self)
        #expect(text.contains("Eisenlager") && text.contains("ferritin: ") && !text.contains("8765"))
        #expect(request.body["output_config"]?["format"]?["type"]?.string == "json_schema")
        #expect(request.body["output_config"]?["effort"]?.string == "low")
        #expect(request.body["tools"] == nil)
        // What went out can be read in the app.
        #expect(request.readableText.contains("name: Eisenlager; unit: ng/ml; reference range: 30 - 400"))
    }

    @Test("A schema has no word that the interface refuses")
    func schema() {
        func check(_ value: JSONValue) {
            guard case .object(let object) = value else { return }
            if object["type"]?.string == "object" {
                #expect(object["additionalProperties"] == false)
                #expect(Set(object["required"]?.array?.compactMap(\.string) ?? []) == Set(object["properties"].map { value -> [String] in
                    if case .object(let all) = value { return Array(all.keys) } else { return [] }
                } ?? []))
            }
            object.values.forEach(check)
        }
        check(ClaudeRequest.labNamesSchema)
    }
}
