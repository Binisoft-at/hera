import Foundation
import Testing
@testable import HeraCore

@Suite("Hera Link between iPhone and Mac")
struct LinkTests {
    @Test("Messages survive being cut into any pieces", arguments: [1, 3, 7, 1_000])
    func pieces(_ size: Int) throws {
        let row = LinkRow(table: "day", key: "2026-12-22", changedAt: Date(timeIntervalSince1970: 1_797_000_000.25), payload: Data((0..<300).map { UInt8($0 % 251) }),
                          fields: ["engines": "day.v2"])
        let messages: [LinkMessage] = [
            .hello(.init(name: "Mac", epoch: nil, through: nil)), .rows(.init(epoch: "a", startsOver: true, rows: [row, row], through: row.changedAt)), .got(2),
            .done(.init(name: "iPhone")),
        ]
        let stream = try messages.reduce(into: Data()) { $0.append(try $1.frame()) }
        var reader = LinkReader(), read: [LinkMessage] = [], position = 0
        while position < stream.count {
            let end = min(stream.count, position + size)
            read += try reader.feed(stream[position..<end])
            position = end
        }
        #expect(read == messages)
    }

    @Test("Foreign data is refused instead of filling the memory")
    func foreign() {
        var reader = LinkReader()
        #expect(throws: LinkError.tooLarge) { try reader.feed(Data("GET / HTTP/1.1\r\n".utf8)) }
        var other = LinkReader()
        #expect(throws: (any Error).self) { try other.feed(Data([0, 0, 0, 2, 9, 1])) }
    }

    @Test("The code can be typed with small letters, spaces and common mix-ups")
    func code() throws {
        for _ in 0..<50 {
            let key = LinkKey.random()
            #expect(key.code.count == 39)
            #expect(LinkKey(code: key.code) == key)
            #expect(LinkKey(code: key.code.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "0", with: "o").replacingOccurrences(of: "1", with: "l")) == key)
        }
        #expect(LinkKey(code: "7KQ2") == nil)
        #expect(LinkKey(code: "") == nil)
        #expect(LinkKey(code: "$$$$") == nil)
    }
}

@Suite("The tour")
struct HeraTourTests {
    @Test("No step is broken, in both languages", arguments: [true, false])
    func catalog(_ german: Bool) {
        HeraLanguage.$forced.withValue(german) {
            let catalog = HeraTour.catalog()
            #expect(catalog.problems().isEmpty, "\(catalog.problems())")
            #expect(catalog.steps.count >= 10)
        }
    }
}
