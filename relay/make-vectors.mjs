// Writes the example the app and its tests compare themselves with. A second implementation (Node's OpenSSL), so a mistake in one shows.
// node make-vectors.mjs > ../Packages/HeraCore/Sources/CircleCore/CircleVectors.swift
import { createPrivateKey, createPublicKey, diffieHellman, hkdfSync, createCipheriv } from "node:crypto";
const raw = (h) => Buffer.from(h, "hex"), be = (n, b) => { const x = Buffer.alloc(8); x.writeBigUInt64BE(BigInt(n)); return x.subarray(8 - b); };
const priv = (k) => createPrivateKey({ key: Buffer.concat([raw("302e020100300506032b656e04220420"), k]), format: "der", type: "pkcs8" });
const pub = (k) => createPublicKey(priv(k)).export({ format: "der", type: "spki" }).subarray(-32);
const agree = (k, p) => diffieHellman({ privateKey: priv(k), publicKey: createPublicKey({ key: Buffer.concat([raw("302a300506032b656e032100"), p]), format: "der", type: "spki" }) });
const kdf = (ikm, salt, info, n) => Buffer.from(hkdfSync("sha256", ikm, salt, Buffer.from("circle.v1 hera " + info), n));
const seal = (text, key, nonce, extra) => { const c = createCipheriv("chacha20-poly1305", key, nonce, { authTagLength: 16 }); c.setAAD(extra); return Buffer.concat([c.update(text), c.final(), c.getAuthTag()]); };

// RFC 7748 6.1
const host = raw("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"), guest = raw("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb");
const hostKey = pub(host), guestKey = pub(guest), shared = agree(host, guestKey);
const secret = raw("000102030405060708090a0b0c0d0e0f"), until = 1798000000;
const invite = Buffer.concat([Buffer.from([1, 1]), be(until, 4), secret, hostKey, Buffer.from([4]), Buffer.from("Lena")]);
const nonce = raw("101112131415161718191a1b");
const reply = Buffer.concat([nonce, seal(Buffer.concat([guestKey, Buffer.from("Jonas")]), kdf(secret, hostKey, "reply key", 32), nonce, hostKey)]);
const d = (use, n) => kdf(Buffer.concat([shared, secret]), Buffer.concat([hostKey, guestKey]), use, n);
const letters = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"; const v = d("code", 8).readBigUInt64BE();
const code = [...Array(12)].map((_, i) => letters[Number((v >> BigInt(59 - 5 * i)) & 31n)]).join("").replace(/(.{4})(?=.)/g, "$1-");
const serial = 1790000000000, content = Buffer.from("Hallo"), head = Buffer.concat([Buffer.from([1]), be(serial, 8)]);
const plain = Buffer.concat([be(content.length, 4), content, Buffer.alloc(1024 - 4 - content.length)]);
const parcel = Buffer.concat([head, nonce, seal(plain, d("key host", 32), nonce, Buffer.concat([head, d("box host", 16)]))]);
const out = { hostPrivate: host, guestPrivate: guest, hostKey, guestKey, shared, secret, nonce, invite, reply, replyBox: kdf(secret, hostKey, "reply box", 16), replyToken: kdf(secret, hostKey, "reply token", 32),
  bond: d("bond", 16), boxHost: d("box host", 16), tokenHost: d("token host", 32), boxGuest: d("box guest", 16), parcelStart: parcel.subarray(0, 64), parcelEnd: parcel.subarray(-32) };
const line = ([k, x]) => `    static let ${k} = hex("${x.toString("hex")}")`;
console.log(`#if DEBUG
import Foundation

/// One whole exchange, made by relay/make-vectors.mjs with Node's own ciphers. If a line here has to change, no link that exists
/// today works any more: raise the version instead. The tests ask it about their plain ciphers, the app in debug builds about CryptoKit.
public enum CircleVectors {
    static let until = Date(timeIntervalSince1970: ${until})
    static let serial: UInt64 = ${serial}
    static let code = "${code}"
    static let parcelLength = ${parcel.length}
${Object.entries(out).map(line).join("\n")}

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
#endif`);
