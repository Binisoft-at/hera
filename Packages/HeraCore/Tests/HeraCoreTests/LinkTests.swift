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
            .done(.init(name: "iPhone")), .done(.init(name: "iPhone", kept: ["a", "b"])),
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

    @Test("The end of a transfer from an older version removes nothing")
    func olderDone() throws {
        struct Old: Codable { var name: String }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let body = try encoder.encode(Old(name: "iPhone"))
        var reader = LinkReader()
        #expect(try reader.feed(Data([0, 0, 0, UInt8(body.count + 1), 4]) + body) == [.done(.init(name: "iPhone", kept: nil))])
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
        // One letter too many or too few is a typing mistake.
        let code = LinkKey.random().code
        #expect(LinkKey(code: code + "A") == nil && LinkKey(code: code + "-ABCD") == nil && LinkKey(code: String(code.dropLast())) == nil)
        #expect(LinkKey(code: "7KQ2") == nil)
        #expect(LinkKey(code: "") == nil)
        #expect(LinkKey(code: "$$$$") == nil)
    }
}

@Suite("Hera Link: what is sent in which piece")
struct LinkBatchTests {
    private func row(_ table: String, _ key: Int, _ moment: Double) -> LinkRow { LinkRow(table: table, key: "\(key)", changedAt: Date(timeIntervalSince1970: moment), payload: nil) }

    /// Like the store: at most `limit` + 1 rows of each table, all of them when they carry the same moment.
    private func batch(_ tables: [[LinkRow]], since: Date?, limit: Int) -> LinkBatch {
        LinkBatch(tables.map { rows in
            let open = rows.filter { $0.changedAt > since ?? .distantPast }.sorted { $0.changedAt < $1.changedAt }, first = Array(open.prefix(limit + 1))
            guard first.count > limit else { return .init(first, isCut: false) }
            return first.first?.changedAt == first.last?.changedAt ? .init(open, isCut: false) : .init(first, isCut: true)
        }, since: since, limit: limit)
    }

    private func transfer(_ tables: [[LinkRow]], limit: Int) -> [LinkBatch] {
        var result: [LinkBatch] = [], since: Date?
        repeat {
            result.append(batch(tables, since: since, limit: limit))
            since = result.last?.through
        } while result.last?.hasMore == true && result.count < 1_000
        return result
    }

    /// Sixty days read in one go carry the same moment. Only 41 of them once reached the Mac.
    @Test("Every row arrives once, also when many were saved in the same moment", arguments: [1, 3, 40])
    func complete(_ limit: Int) {
        var dice = SystemRandomNumberGenerator()
        for moments in [1, 2, 5, 400] {
            let tables = ["day", "health", "series"].map { table in (0..<Int.random(in: 0...150, using: &dice)).map { row(table, $0, Double(Int.random(in: 1...moments, using: &dice))) } }
            let sent = transfer(tables, limit: limit), all = tables.flatMap { $0 }
            #expect(sent.flatMap(\.rows).count == all.count)
            #expect(Set(sent.flatMap(\.rows).map { $0.table + $0.key }).count == all.count)
            #expect(sent.last?.through == all.map(\.changedAt).max())
            // `through` never promises more than what was sent.
            var arrived: Set<String> = []
            for batch in sent {
                arrived.formUnion(batch.rows.map { $0.table + $0.key })
                #expect(all.filter { $0.changedAt <= batch.through ?? .distantPast }.allSatisfy { arrived.contains($0.table + $0.key) })
            }
        }
    }

    @Test("Nothing new")
    func empty() {
        let since = Date(timeIntervalSince1970: 5)
        #expect(LinkBatch([], since: since, limit: 40) == batch([[row("day", 1, 5)]], since: since, limit: 40))
        #expect(LinkBatch([], since: since, limit: 40).through == since && !LinkBatch([], since: since, limit: 40).hasMore)
    }

    @Test("Another version is refused before health data is sent")
    func version() {
        #expect(throws: LinkError.otherVersion(99)) { try LinkMessage.Hello(version: 99, name: "Mac").check() }
        #expect(throws: Never.self) { try LinkMessage.Hello(name: "Mac").check() }
        #expect((LinkError.otherVersion(2) as Error).localizedDescription == "Your iPhone and your Mac have different versions of Hera. Update both.")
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
