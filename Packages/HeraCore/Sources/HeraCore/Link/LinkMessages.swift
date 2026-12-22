import Foundation

// Hera Link: the iPhone sends its results straight to the Mac on the same network. Health data may not go through iCloud,
// so the two talk directly, encrypted with a key that only the owner's devices know.
//
// The Mac listens, the iPhone connects. Mac: `hello` with what it has. iPhone: `rows` in batches, each answered with `got`,
// then `done`. Every frame is 4 bytes of length, 1 byte of kind and a binary property list.

/// One row of the device-only store, copied as it is. The payload stays packed.
public struct LinkRow: Codable, Equatable, Sendable {
    public var table: String
    /// Day, metric or id: what makes the row unique in its table.
    public var key: String
    public var changedAt: Date
    public var payload: Data?
    /// Small columns next to the payload.
    public var fields: [String: String]

    public init(table: String, key: String, changedAt: Date, payload: Data?, fields: [String: String] = [:]) {
        self.table = table
        self.key = key
        self.changedAt = changedAt
        self.payload = payload
        self.fields = fields
    }
}

public enum LinkMessage: Equatable, Sendable {
    /// `epoch` changes when the iPhone's data was deleted or lost; `through` is the newest change this Mac has (`LinkPlace`).
    public struct Hello: Codable, Equatable, Sendable {
        public var version: Int
        public var name: String
        public var epoch: String?
        public var through: Date?

        public init(version: Int = LinkMessage.version, name: String, epoch: String? = nil, through: Date? = nil) {
            self.version = version
            self.name = name
            self.epoch = epoch
            self.through = through
        }
    }

    public struct Rows: Codable, Equatable, Sendable {
        public var epoch: String
        /// The first piece of everything the iPhone has. What the Mac got before doesn't count as arrived any more.
        public var startsOver: Bool
        /// The person deleted the health data on the iPhone, so the Mac deletes its copies before it saves these rows. An iPhone that
        /// only lost its archive doesn't ask for that: the Mac may have the last copies then.
        public var erases: Bool
        public var rows: [LinkRow]
        /// Everything up to this moment has arrived once these rows are saved.
        public var through: Date?

        public init(epoch: String, startsOver: Bool, erases: Bool = false, rows: [LinkRow], through: Date?) {
            self.epoch = epoch
            self.startsOver = startsOver
            self.erases = erases
            self.rows = rows
            self.through = through
        }
    }

    public struct Done: Codable, Equatable, Sendable {
        public var name: String
        /// Lab reports and values the person deleted for good, which leaves no row that could be sent (`LinkEntries`).
        public var gone: [String]?
        /// The unit the iPhone shows glucose in when nothing was chosen in Hera. The Mac can't ask Apple Health.
        public var glucoseUnit: String?

        public init(name: String, gone: [String]? = nil, glucoseUnit: String? = nil) {
            self.name = name
            self.gone = gone
            self.glucoseUnit = glucoseUnit
        }
    }

    /// Raised when the other side would read a message wrongly. Then both devices need the same version of Hera.
    /// 2: the Mac only deletes what the person has deleted.
    public static let version = 2
    /// A frame larger than this can't be ours.
    public static let largestFrame = 64 * 1_024 * 1_024

    case hello(Hello)
    case rows(Rows)
    case got(Int)
    case done(Done)

    private var kind: UInt8 {
        switch self {
        case .hello: 1
        case .rows: 2
        case .got: 3
        case .done: 4
        }
    }

    public func frame() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let body: Data = switch self {
        case .hello(let hello): try encoder.encode(hello)
        case .rows(let rows): try encoder.encode(rows)
        case .got(let count): try encoder.encode([count])
        case .done(let done): try encoder.encode(done)
        }
        let length = UInt32(body.count + 1)
        var data = Data([UInt8(length >> 24 & 0xFF), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF), kind])
        data.append(body)
        return data
    }

    fileprivate init(kind: UInt8, body: Data) throws {
        let decoder = PropertyListDecoder()
        switch kind {
        case 1: self = .hello(try decoder.decode(Hello.self, from: body))
        case 2: self = .rows(try decoder.decode(Rows.self, from: body))
        case 3: self = .got(try decoder.decode([Int].self, from: body).first ?? 0)
        case 4: self = .done(try decoder.decode(Done.self, from: body))
        default: throw LinkError.unknownMessage
        }
    }
}

public enum LinkError: Error, Equatable {
    case unknownMessage, tooLarge
    case otherVersion(Int)
}

extension LinkError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unknownMessage, .tooLarge: tr("The other device sent something Hera can't read.", "Das andere Gerät hat etwas geschickt, das Hera nicht lesen kann.")
        case .otherVersion: tr("Your iPhone and your Mac have different versions of Hera. Update both.",
                               "iPhone und Mac haben verschiedene Hera-Versionen. Aktualisiere beide.")
        }
    }
}

extension LinkMessage.Hello {
    /// Refuses a device that speaks another version, before any health data is sent.
    public func check() throws {
        guard version == LinkMessage.version else { throw LinkError.otherVersion(version) }
    }
}

/// The next piece of a transfer, cut so that no row is left behind.
public struct LinkBatch: Equatable, Sendable {
    /// Changed rows of one table, oldest change first.
    public struct Table: Sendable {
        public var rows: [LinkRow]
        /// Only the first rows were read; there are more.
        public var isCut: Bool

        public init(_ rows: [LinkRow], isCut: Bool) {
            self.rows = rows
            self.isCut = isCut
        }
    }

    public var rows: [LinkRow]
    /// Everything changed up to here is in `rows` or was sent before.
    public var through: Date?
    public var hasMore: Bool

    /// Many rows can carry the same moment, for example all days of one read. They travel together: the next batch only asks for
    /// what changed later. Of a table that was cut, the last moment may be incomplete, so it waits for the next batch.
    public init(_ tables: [Table], since: Date?, limit: Int) {
        let border = tables.filter(\.isCut).compactMap(\.rows.last?.changedAt).min()
        let all = tables.flatMap(\.rows).sorted { $0.changedAt < $1.changedAt }
        var ready = all.filter { row in border.map { row.changedAt < $0 } ?? true }
        if ready.count > limit, limit > 0 {
            let edge = ready[limit - 1].changedAt
            ready = ready.filter { $0.changedAt <= edge }
        }
        rows = ready
        through = ready.last?.changedAt ?? since
        hasMore = ready.count < all.count
    }
}

/// Puts frames together from whatever pieces the network delivers.
public struct LinkReader: Sendable {
    private var buffer = Data()

    public init() {}

    public mutating func feed(_ data: Data) throws -> [LinkMessage] {
        buffer.append(data)
        var messages: [LinkMessage] = []
        while buffer.count >= 5 {
            let start = buffer.startIndex
            let length = (0..<4).reduce(0) { $0 << 8 | Int(buffer[start + $1]) }
            guard length > 0, length <= LinkMessage.largestFrame else { throw LinkError.tooLarge }
            guard buffer.count >= 4 + length else { break }
            let kind = buffer[start + 4], body = buffer[(start + 5)..<(start + 4 + length)]
            messages.append(try LinkMessage(kind: kind, body: Data(body)))
            buffer = Data(buffer[(start + 4 + length)...])
        }
        return messages
    }
}

/// The secret both devices share. It travels through the owner's iCloud Keychain; the code is for typing it by hand.
public struct LinkKey: Equatable, Sendable {
    public static let length = 20
    public let bytes: Data

    public init?(bytes: Data) {
        guard bytes.count == Self.length else { return nil }
        self.bytes = bytes
    }

    public static func random() -> LinkKey {
        var generator = SystemRandomNumberGenerator()
        let bytes = Data((0..<length).map { _ in UInt8.random(in: 0...255, using: &generator) })
        return LinkKey(bytes: bytes)!
    }

    /// Without I, L, O and U, so nothing is misread.
    private static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// "7KQ2-M4XR-…": 32 letters for 160 bits.
    public var code: String {
        var text = "", value = 0, bits = 0
        for byte in bytes {
            value = value << 8 | Int(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                text.append(Self.letters[value >> bits & 31])
                value &= (1 << bits) - 1
            }
        }
        return stride(from: 0, to: text.count, by: 4).map { String(text.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }

    public init?(code: String) {
        var bytes = Data(), value = 0, bits = 0
        let typed = code.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        // One letter too many is a typing mistake. Without this check it would be cut off silently.
        guard typed.count == Self.length * 8 / 5 else { return nil }
        for letter in typed {
            let clear: Character = letter == "O" ? "0" : letter == "I" || letter == "L" ? "1" : letter
            guard let index = Self.letters.firstIndex(of: clear) else { return nil }
            value = value << 5 | index
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8(value >> bits & 255))
                value &= (1 << bits) - 1
            }
        }
        self.init(bytes: bytes)
    }
}
