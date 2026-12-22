import HeraBase
import HeraLabs
import Testing
@testable import HeraCore

@Suite("Sources of the lab values")
struct LabSourcesTests {
    private let library = LabLibrary.shared

    @Test("Every line has a link and says what it is for, and no link is there twice")
    func complete() {
        for marker in library.markers {
            let sources = marker.sources
            #expect(Set(sources.map(\.address)).count == sources.count, "\(marker.id)")
            #expect(sources.allSatisfy { $0.url != nil && $0.title.en.contains(": ") && $0.title.de.contains(": ") }, "\(marker.id)")
        }
        #expect(library.markers.filter { !$0.sources.isEmpty }.count > 100)
    }

    @Test("One page for two things is one line")
    func merged() throws {
        let glucose = try #require(library["glucose"])
        #expect(glucose.sources.first?.title.en == "Study on PubMed: typical range, best zone" && glucose.sources.count == 2)
        #expect(LabPublisher.name("https://example.org/a").en == "example.org")
        #expect(LabPublisher.name("https://www.npmjs.com/package/a").en.contains("not a medical source"))
    }
}
