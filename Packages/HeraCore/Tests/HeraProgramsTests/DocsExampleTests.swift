import Foundation
import Testing
@testable import HeraPrograms

/// The example in docs/IMPORT.md is what people copy first, so it has to import without a complaint.
struct DocsExampleTests {
    @Test func theExampleInTheDocsImportsCleanly() throws {
        var root = URL(filePath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let page = try String(contentsOf: root.appending(path: "docs/IMPORT.md"), encoding: .utf8)
        let file = try #require(page.components(separatedBy: "```csv\n").dropFirst().first?.components(separatedBy: "```").first)
        let reading = HeraFileImporter.read(file)
        #expect(reading.problems.isEmpty, "\(reading.problems)")
        let program = try #require(reading.file.programs.first)
        #expect(program.title == "Ruhige Nächte")
        #expect(program.items.count == 2)
    }
}
