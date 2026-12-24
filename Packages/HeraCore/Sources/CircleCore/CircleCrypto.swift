import Foundation

/// The ciphers a circle needs. In the app CryptoKit does the work, in the tests a plain version that is checked against the RFCs.
public protocol CircleCrypto: Sendable {
    func random(_ count: Int) -> Data
    /// X25519, 32 bytes each.
    func newPrivateKey() -> Data
    func publicKey(of privateKey: Data) throws -> Data
    func agree(_ privateKey: Data, with publicKey: Data) throws -> Data
    /// HKDF with SHA-256.
    func derive(_ secret: Data, salt: Data, info: Data, length: Int) -> Data
    /// ChaCha20-Poly1305 with a nonce of 12 bytes. The result ends with the tag of 16 bytes.
    func seal(_ plain: Data, key: Data, nonce: Data, extra: Data) throws -> Data
    func open(_ sealed: Data, key: Data, nonce: Data, extra: Data) throws -> Data
}

public enum CircleError: Error, Equatable, Sendable {
    /// Cut off, damaged or from something else.
    case unreadable
    /// Made by a newer version of the app.
    case newerVersion
    /// An invitation for another Binisoft app.
    case otherApp
    case expired
    /// Sealed with another key.
    case wrongKey
    /// Older than what is already known, for example the same file opened twice.
    case old
    case tooLarge
}

/// The app a circle belongs to. Part of every key, so a link in one app never opens anything in another.
public enum CircleApp: UInt8, Sendable, CaseIterable {
    case hera = 1, george = 2

    var label: String { self == .hera ? "hera" : "george" }
}

extension Data {
    static func label(_ app: CircleApp, _ use: String) -> Data { Data("circle.v1 \(app.label) \(use)".utf8) }

    static func bigEndian(_ value: UInt64, bytes: Int) -> Data {
        Data((0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> UInt64(8 * $0)) })
    }

    var bigEndianValue: UInt64 { reduce(0) { $0 << 8 | UInt64($1) } }

    public var hex: String { map { String(format: "%02x", $0) }.joined() }

    /// Base64 for links: "-" and "_" instead of "+" and "/", no "=".
    public var linkText: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public init?(linkText: String) {
        let plain = linkText.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}

/// Takes bytes from the front and never reads over the end.
struct ByteReader {
    private var rest: Data

    init(_ data: Data) { rest = data }

    var isEmpty: Bool { rest.isEmpty }

    mutating func take(_ count: Int) throws -> Data {
        guard count >= 0, rest.count >= count else { throw CircleError.unreadable }
        defer { rest = Data(rest.dropFirst(count)) }
        return Data(rest.prefix(count))
    }

    mutating func byte() throws -> UInt8 { try take(1)[0] }
    mutating func all() -> Data { defer { rest = Data() }; return rest }
}

/// A name as people type it: one line, nothing invisible, not longer than a card has room for.
public enum CircleName {
    public static let longest = 30
    /// Emoji of a whole family need many bytes, and the length has to fit into one.
    private static let mostBytes = 120

    public static func clean(_ text: String) -> String {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        // The joiner inside emoji stays, marks that turn the direction of writing go.
        let shown = text.unicodeScalars.map { hidden.contains($0.properties.generalCategory) && $0 != "\u{200D}" ? " " : Character($0) }
        var name = String(String(shown).split(separator: " ").joined(separator: " ").prefix(longest))
        while name.utf8.count > mostBytes { name.removeLast() }
        return name
    }
}
