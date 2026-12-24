import Foundation

/// What one person gives the other to begin with: a fresh public key and a secret that only the holder of the link knows. The relay
/// never sees either. Works once, because the first answer closes it.
public struct CircleInvite: Equatable, Sendable {
    public static let version: UInt8 = 1
    public static let secretLength = 16

    public let app: CircleApp
    public let until: Date
    let secret: Data
    let hostKey: Data
    /// How the person who invites calls themselves.
    public let name: String

    /// - Returns: the invitation and the private key that stays on the device.
    public static func make(app: CircleApp, name: String, until: Date, crypto: any CircleCrypto) throws -> (invite: CircleInvite, privateKey: Data) {
        let key = crypto.newPrivateKey()
        let invite = CircleInvite(app: app, until: Date(timeIntervalSince1970: until.timeIntervalSince1970.rounded(.down)), secret: crypto.random(secretLength),
                                  hostKey: try crypto.publicKey(of: key), name: CircleName.clean(name))
        return (invite, key)
    }

    init(app: CircleApp, until: Date, secret: Data, hostKey: Data, name: String) {
        self.app = app
        self.until = until
        self.secret = secret
        self.hostKey = hostKey
        self.name = name
    }

    public func isOpen(at now: Date) -> Bool { now < until }

    // version, app, until (4), secret (16), public key (32), length of the name, name
    public var bytes: Data {
        let name = Data(name.utf8)
        return Data([Self.version, app.rawValue]) + Data.bigEndian(UInt64(max(0, until.timeIntervalSince1970)), bytes: 4) + secret + hostKey + Data([UInt8(name.count)]) + name
    }

    public init(bytes: Data, for expected: CircleApp) throws {
        var reader = ByteReader(bytes)
        guard try reader.byte() == Self.version else { throw CircleError.newerVersion }
        guard let app = CircleApp(rawValue: try reader.byte()), app == expected else { throw CircleError.otherApp }
        let until = Date(timeIntervalSince1970: Double(try reader.take(4).bigEndianValue))
        let secret = try reader.take(Self.secretLength), key = try reader.take(32)
        let length = Int(try reader.byte()), text = try reader.take(length)
        // A link that lost its end in a messenger is noticed here.
        guard reader.isEmpty, let name = String(data: text, encoding: .utf8) else { throw CircleError.unreadable }
        self.init(app: app, until: until, secret: secret, hostKey: key, name: CircleName.clean(name))
    }

    private func derived(_ use: String, _ length: Int, _ crypto: any CircleCrypto) -> Data {
        crypto.derive(secret, salt: hostKey, info: .label(app, use), length: length)
    }

    /// Where the answer waits. Only the first one is taken there.
    public func replyBox(_ crypto: any CircleCrypto) -> CircleBox { CircleBox(id: derived("reply box", 16, crypto), token: derived("reply token", 32, crypto)) }

    // MARK: The answer

    /// The other person says yes. - Returns: the sealed answer and the bond for this device.
    public func accept(name: String, crypto: any CircleCrypto) throws -> (reply: Data, bond: CircleBond) {
        let key = crypto.newPrivateKey(), own = try crypto.publicKey(of: key), nonce = crypto.random(12)
        let plain = own + Data(CircleName.clean(name).utf8)
        let reply = nonce + (try crypto.seal(plain, key: derived("reply key", 32, crypto), nonce: nonce, extra: hostKey))
        return (reply, try CircleBond(app: app, secret: secret, hostKey: hostKey, guestKey: own, privateKey: key, isHost: false, crypto: crypto))
    }

    /// The person who invited reads the answer. - Returns: how the other one calls themselves, and the bond.
    public func open(reply: Data, privateKey: Data, crypto: any CircleCrypto) throws -> (name: String, bond: CircleBond) {
        var reader = ByteReader(reply)
        let nonce = try reader.take(12)
        var plain = ByteReader(try crypto.open(reader.all(), key: derived("reply key", 32, crypto), nonce: nonce, extra: hostKey))
        let guestKey = try plain.take(32)
        guard let name = String(data: plain.all(), encoding: .utf8) else { throw CircleError.unreadable }
        let bond = try CircleBond(app: app, secret: secret, hostKey: hostKey, guestKey: guestKey, privateKey: privateKey, isHost: true, crypto: crypto)
        return (CircleName.clean(name), bond)
    }
}
