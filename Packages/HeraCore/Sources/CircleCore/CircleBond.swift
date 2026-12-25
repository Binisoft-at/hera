import Foundation

/// One place on the relay: a random-looking address and the word that opens it.
public struct CircleBox: Codable, Equatable, Hashable, Sendable {
    public let id: Data
    public let token: Data

    public init(id: Data, token: Data) {
        self.id = id
        self.token = token
    }
}

/// Everything two people share: one key and one box for each direction. Both sides work out the same, so nothing of it is ever sent.
/// Kept in the keychain as it is; the private key it was made from isn't needed any more.
public struct CircleBond: Codable, Equatable, Sendable {
    /// The same on both sides and on every device of a person.
    public let id: Data
    let sendKey: Data
    let receiveKey: Data
    /// I write here, the other person reads.
    public let mine: CircleBox
    /// The other person writes here, I read.
    public let theirs: CircleBox
    /// "7KQ2-M4XR-9TBC": the same on both devices, unless somebody sits in between.
    public let code: String

    init(app: CircleApp, secret: Data, hostKey: Data, guestKey: Data, privateKey: Data, isHost: Bool, crypto: any CircleCrypto) throws {
        guard hostKey != guestKey else { throw CircleError.unreadable }
        let shared = try crypto.agree(privateKey, with: isHost ? guestKey : hostKey)
        // A key made to give everybody the same result.
        guard shared.contains(where: { $0 != 0 }) else { throw CircleError.unreadable }
        func derived(_ use: String, _ length: Int) -> Data { crypto.derive(shared + secret, salt: hostKey + guestKey, info: .label(app, use), length: length) }
        func box(_ way: String) -> CircleBox { CircleBox(id: derived("box \(way)", 16), token: derived("token \(way)", 32)) }
        let out = isHost ? "host" : "guest", back = isHost ? "guest" : "host"
        id = derived("bond", 16)
        sendKey = derived("key \(out)", 32)
        receiveKey = derived("key \(back)", 32)
        mine = box(out)
        theirs = box(back)
        code = CircleCode.text(derived("code", 8))
    }

    // MARK: Parcels

    public static let parcelVersion: UInt8 = 1
    /// Also the limit of the relay.
    public static let largestParcel = 65_536
    /// The size says a little about what is inside, so parcels only grow in steps.
    private static let step = 1_024

    /// Milliseconds since 1970, and always more than the last one. After the largest there is it starts again: only somebody with a program of
    /// their own can have put that there.
    public static func serial(after last: UInt64?, now: Date) -> UInt64 { max(UInt64(max(0, now.timeIntervalSince1970) * 1_000), (last ?? 0) &+ 1) }

    /// version, serial (8), nonce (12), sealed text with tag
    public func seal(_ content: Data, serial: UInt64, crypto: any CircleCrypto) throws -> Data {
        var plain = Data.bigEndian(UInt64(content.count), bytes: 4) + content
        plain += Data(count: (Self.step - plain.count % Self.step) % Self.step)
        let nonce = crypto.random(12), head = Data([Self.parcelVersion]) + Data.bigEndian(serial, bytes: 8)
        let parcel = head + nonce + (try crypto.seal(plain, key: sendKey, nonce: nonce, extra: head + mine.id))
        guard parcel.count <= Self.largestParcel else { throw CircleError.tooLarge }
        return parcel
    }

    /// - Parameter last: the serial of the newest parcel that was opened. Whoever keeps the relay can't bring back an old one.
    public func open(_ parcel: Data, after last: UInt64?, crypto: any CircleCrypto) throws -> (content: Data, serial: UInt64) {
        let (content, serial) = try open(parcel, key: receiveKey, from: theirs, crypto: crypto)
        if let last, serial <= last { throw CircleError.old }
        return (content, serial)
    }

    /// What this side has put on the relay, perhaps with another device of the same person.
    public func openOwn(_ parcel: Data, crypto: any CircleCrypto) throws -> (content: Data, serial: UInt64) { try open(parcel, key: sendKey, from: mine, crypto: crypto) }

    private func open(_ parcel: Data, key: Data, from box: CircleBox, crypto: any CircleCrypto) throws -> (content: Data, serial: UInt64) {
        guard parcel.count <= Self.largestParcel else { throw CircleError.tooLarge }
        guard let version = parcel.first else { throw CircleError.unreadable }
        guard version == Self.parcelVersion else { throw CircleError.newerVersion }
        var reader = ByteReader(parcel)
        let head = try reader.take(9), nonce = try reader.take(12), serial = Data(head.dropFirst()).bigEndianValue
        var plain = ByteReader(try crypto.open(reader.all(), key: key, nonce: nonce, extra: head + box.id))
        let length = Int(try plain.take(4).bigEndianValue)
        return (try plain.take(length), serial)
    }
}

/// Twelve letters that two people can read to each other. Without I, L, O and U.
enum CircleCode {
    private static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    static func text(_ bytes: Data) -> String {
        let value = bytes.prefix(8).bigEndianValue
        let all = (0..<12).map { letters[Int(value >> UInt64(59 - 5 * $0) & 31)] }
        return stride(from: 0, to: 12, by: 4).map { String(all[$0..<$0 + 4]) }.joined(separator: "-")
    }
}
