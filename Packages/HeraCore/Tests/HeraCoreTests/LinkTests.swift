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
            .hello(.init(name: "Mac", epoch: nil, through: nil)), .rows(.init(epoch: "a", startsOver: true, erases: true, rows: [row, row], through: row.changedAt)), .got(2),
            .done(.init(name: "iPhone")), .done(.init(name: "iPhone", gone: ["a", "b"], glucoseUnit: GlucoseUnit.millimoles.rawValue)),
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
        #expect(try reader.feed(Data([0, 0, 0, UInt8(body.count + 1), 4]) + body) == [.done(.init(name: "iPhone", gone: nil, glucoseUnit: nil))])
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

/// The Mac may have the last copies, so it only deletes what the person has deleted.
@Suite("Hera Link: what the Mac deletes and what it keeps")
struct LinkPlaceTests {
    private let moment = Date(timeIntervalSince1970: 1_797_000_000.25)

    /// The two archives and one transfer between them, the way the app does it. `lab` stands for lab reports and own values.
    private struct Devices {
        var iPhone = LinkPlace(), entries = LinkEntries(), lab: Set<String> = [], days: Set<String> = []
        var mac = LinkPlace(), macLab: Set<String> = [], macDays: Set<String> = []

        mutating func transfer(at moment: Date) throws -> LinkPlace.Start {
            let gone = entries.gone(present: lab.sorted()), epoch = iPhone.begin()
            let start = iPhone.start(for: .init(name: "Mac", epoch: mac.epoch, through: mac.through))
            let rows = LinkMessage.Rows(epoch: epoch, startsOver: start.startsOver, erases: start.erases, rows: [], through: moment)
            let next = try mac.after(rows)
            if rows.erases { macDays = [] }
            macLab.formUnion(lab)
            macDays.formUnion(days)
            mac = next
            macLab.subtract(gone)
            return start
        }
    }

    private func linked() throws -> Devices {
        var devices = Devices()
        devices.lab = ["blood", "waist"]
        devices.days = ["monday"]
        #expect(try devices.transfer(at: moment) == .init(startsOver: true, erases: false))
        #expect(devices.macLab == devices.lab && devices.macDays == devices.days)
        #expect(try devices.transfer(at: moment + 1) == .init(since: moment, startsOver: false, erases: false))
        #expect(devices.mac.through == moment + 1)
        return devices
    }

    @Test("Only what was deleted for good goes from the Mac")
    func deleted() throws {
        var devices = try linked()
        devices.lab = ["blood"]
        _ = try devices.transfer(at: moment + 2)
        #expect(devices.macLab == ["blood"])
    }

    @Test("A restored or new iPhone has an empty archive, and the Mac keeps the last copies", arguments: [1, 3])
    func restored(_ transfers: Int) throws {
        var devices = try linked()
        (devices.iPhone, devices.entries, devices.lab, devices.days) = (LinkPlace(), LinkEntries(), [], [])
        #expect(try devices.transfer(at: moment + 2) == .init(startsOver: true, erases: false))
        // Also later, when the new archive has entries of its own and one of them is deleted.
        devices.lab = ["new", "wrong"]
        for number in 0..<transfers { _ = try devices.transfer(at: moment + 3 + Double(number)) }
        devices.lab = ["new"]
        _ = try devices.transfer(at: moment + 9)
        #expect(devices.macLab == ["blood", "waist", "new"] && devices.macDays == ["monday"])
        // Deleting the health data of the new archive says nothing about lab reports, and deleting everything only about its own.
        devices.iPhone.end()
        #expect(try devices.transfer(at: moment + 10) == .init(startsOver: true, erases: true))
        #expect(devices.macLab == ["blood", "waist", "new"] && devices.macDays.isEmpty)
        devices.iPhone.end()
        devices.lab = []
        _ = try devices.transfer(at: moment + 11)
        #expect(devices.macLab == ["blood", "waist"])
    }

    @Test("An archive that comes back older doesn't delete what it never knew")
    func older() throws {
        var devices = try linked()
        let backup = (devices.iPhone, devices.entries, devices.lab)
        devices.lab.insert("newer")
        _ = try devices.transfer(at: moment + 2)
        (devices.iPhone, devices.entries, devices.lab) = backup
        _ = try devices.transfer(at: moment + 3)
        #expect(devices.macLab == ["blood", "waist", "newer"])
    }

    @Test("Deleting everything reaches a Mac that was off for a long time")
    func everything() throws {
        var devices = try linked()
        for _ in 0..<2 {
            devices.iPhone.end()
            (devices.lab, devices.days) = ([], [])
            _ = devices.iPhone.begin()
        }
        #expect(try devices.transfer(at: moment + 2).erases)
        #expect(devices.macLab.isEmpty && devices.macDays.isEmpty)
        #expect(try !devices.transfer(at: moment + 3).startsOver)
    }

    @Test("A Mac that lost or deleted its copies gets everything again")
    func mac() throws {
        var devices = try linked()
        devices.mac.end()
        // Rows that were still on their way would leave a gap.
        #expect(throws: LinkError.unknownMessage) {
            try devices.mac.after(.init(epoch: devices.iPhone.epoch ?? "", startsOver: false, rows: [], through: moment + 2))
        }
        #expect(try devices.transfer(at: moment + 3) == .init(startsOver: true, erases: false))
        #expect(try devices.transfer(at: moment + 4) == .init(since: moment + 3, startsOver: false, erases: false))
    }

    @Test("Both notes survive being stored to the bit")
    func stored() throws {
        var place = LinkPlace(), entries = LinkEntries()
        _ = place.begin()
        place.end()
        place = try place.after(.init(epoch: "a", startsOver: true, rows: [], through: moment))
        _ = entries.gone(present: ["a"])
        #expect(try JSONDecoder().decode(LinkPlace.self, from: JSONEncoder().encode(place)) == place && place.through == moment)
        #expect(try JSONDecoder().decode(LinkEntries.self, from: JSONEncoder().encode(entries)) == entries)
    }

    @Test("The Mac shows glucose in the unit of the iPhone")
    func unit() throws {
        for unit in GlucoseUnit.allCases {
            var reader = LinkReader()
            guard case .done(let done)? = try reader.feed(LinkMessage.done(.init(name: "iPhone", glucoseUnit: unit.rawValue)).frame()).first else {
                Issue.record("no message")
                continue
            }
            #expect(done.glucoseUnit.flatMap(GlucoseUnit.init(rawValue:)) == unit)
        }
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

    @Test("People who know Hera see only what is new")
    func news() {
        let ids = HeraTour.catalog().steps(newerThan: 3).map(\.id)
        #expect(ids == ["whats-new", "health", "graph", "chats", "sign", "circle", "watch-night", "finish"])
    }

    @Test("The Health Score comes before the day changes, because Home shows it only today")
    func order() throws {
        let ids = HeraTour.catalog().steps.map(\.id)
        #expect(try #require(ids.firstIndex(of: "health")) < #require(ids.firstIndex(of: "day")))
    }

    @Test("The step about the night names the row that is on the watch", arguments: [true, false])
    func nightOnWatch(_ german: Bool) throws {
        try HeraLanguage.$forced.withValue(german) {
            let step = try #require(HeraTour.catalog().steps.first { $0.id == "watch-night" })
            #expect(step.body.contains(LocalText.nightOnWatch.text))
        }
    }

    @Test("On the Mac nobody taps or swipes, and every button that is named can be seen on the practice page", arguments: [true, false])
    func mac(_ german: Bool) throws {
        try HeraLanguage.$forced.withValue(german) {
            let steps = HeraTour.catalog().allSteps
            let touch = german ? ["Tippe", "tippe", "Wisch", "wisch", "Finger", "Stern"] : ["Tap", "tap ", "Swipe", "swipe", "finger", "the star "]
            // The step about the night is done on the watch, and that one is tapped.
            for step in steps where step.id != "watch-night" { #expect(!touch.contains { step.macBody.contains($0) }, "\(step.id): \(step.macBody)") }
            // Both stand on Home and nowhere else, and the step before can end on another page.
            for id in ["create", "presence"] {
                let step = try #require(steps.first { $0.id == id })
                #expect(step.macBody.contains(german ? "Startseite" : "on Home"), "\(id): \(step.macBody)")
            }
        }
    }

    @Test("Every text is short enough for the bubble", arguments: [true, false])
    func short(_ german: Bool) {
        HeraLanguage.$forced.withValue(german) {
            for step in HeraTour.catalog().allSteps {
                #expect(step.title.count <= 44, "\(step.id): \(step.title.count)")
                #expect(step.body.count <= 240 && step.macBody.count <= 240, "\(step.id): \(step.body.count)")
            }
        }
    }
}
