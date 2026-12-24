#if DEBUG
import Foundation

/// One whole exchange, made by relay/make-vectors.mjs with Node's own ciphers. If a line here has to change, no link that exists
/// today works any more: raise the version instead. The tests ask it about their plain ciphers, the app in debug builds about CryptoKit.
public enum CircleVectors {
    static let until = Date(timeIntervalSince1970: 1798000000)
    static let serial: UInt64 = 1790000000000
    static let code = "1DEV-4751-486S"
    static let parcelLength = 1061
    static let hostPrivate = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    static let guestPrivate = hex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
    static let hostKey = hex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
    static let guestKey = hex("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
    static let shared = hex("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742")
    static let secret = hex("000102030405060708090a0b0c0d0e0f")
    static let nonce = hex("101112131415161718191a1b")
    static let invite = hex("01016b2b4d80000102030405060708090a0b0c0d0e0f8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a044c656e61")
    static let reply = hex("101112131415161718191a1b640e99ed09ef8871f5ba0984ea93d615c729849a5972aaa0ace0b350f0cab84d887dbe53e1a65d6591b5e92f8653c5aa76408759fb")
    static let replyBox = hex("4002bf4e9c4872006289ef2ab6b537ac")
    static let replyToken = hex("74fc24d534f2e6620875a941796f8de4ee7a750abc71b57d0840b768f74b924c")
    static let bond = hex("39c4b7222e0aa03e7dd7c06f05d87c2b")
    static let boxHost = hex("6745d26202933282e6bcf6ef5d50818f")
    static let tokenHost = hex("2291abe80065f8fdec733ca399683bbf7c915e067724166d56faef270eb1c31c")
    static let boxGuest = hex("cf25b5eb88590115c4ea0cbf2a6f5032")
    static let parcelStart = hex("01000001a0c4506c00101112131415161718191a1bb9e13f8776732244d679d4a3a67785a78ef06f102344630e9d8168cc42059d29ee86901c7bb6cb3331f109")
    static let parcelEnd = hex("d9b3aeaa6a29d478773b2027ed87599235a99347c74426a9b4a19eb1af5dff55")

    static func hex(_ text: String) -> Data {
        let digits = Array(text)
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }

    /// Gives out the keys, the secret and the nonce of the example instead of new ones.
    private struct Fixed: CircleCrypto {
        let key: Data, real: any CircleCrypto
        func random(_ count: Int) -> Data { count == 12 ? nonce : secret }
        func newPrivateKey() -> Data { key }
        func publicKey(of privateKey: Data) throws -> Data { try real.publicKey(of: privateKey) }
        func agree(_ privateKey: Data, with publicKey: Data) throws -> Data { try real.agree(privateKey, with: publicKey) }
        func derive(_ secret: Data, salt: Data, info: Data, length: Int) -> Data { real.derive(secret, salt: salt, info: info, length: length) }
        func seal(_ plain: Data, key: Data, nonce: Data, extra: Data) throws -> Data { try real.seal(plain, key: key, nonce: nonce, extra: extra) }
        func open(_ sealed: Data, key: Data, nonce: Data, extra: Data) throws -> Data { try real.open(sealed, key: key, nonce: nonce, extra: extra) }
    }

    /// What doesn't come out as in the example. Empty = these ciphers are right.
    public static func mistakes(_ crypto: any CircleCrypto) throws -> [String] {
        var wrong: [String] = []
        func check(_ name: String, _ isRight: Bool) { if !isRight { wrong.append(name) } }
        let host = Fixed(key: hostPrivate, real: crypto), guest = Fixed(key: guestPrivate, real: crypto)
        check("agreement", try crypto.agree(hostPrivate, with: guestKey) == shared && crypto.agree(guestPrivate, with: hostKey) == shared)
        let (made, key) = try CircleInvite.make(app: .hera, name: "Lena", until: until, crypto: host)
        check("invitation", made.bytes == invite)
        check("reply box", made.replyBox(crypto) == CircleBox(id: replyBox, token: replyToken))
        let (answer, there) = try made.accept(name: "Jonas", crypto: guest)
        check("answer", answer == reply)
        let (name, here) = try made.open(reply: answer, privateKey: key, crypto: crypto)
        check("name", name == "Jonas")
        check("bond", here.id == bond && there.id == bond && here.code == code && there.code == code)
        check("boxes", here.mine == CircleBox(id: boxHost, token: tokenHost) && there.theirs == here.mine && here.theirs.id == boxGuest && there.mine == here.theirs)
        let parcel = try here.seal(Data("Hallo".utf8), serial: serial, crypto: host)
        check("parcel", parcel.count == parcelLength && parcel.prefix(64) == parcelStart && parcel.suffix(32) == parcelEnd)
        check("opening", try there.open(parcel, after: nil, crypto: crypto).content == Data("Hallo".utf8))
        return wrong
    }
}
#endif
