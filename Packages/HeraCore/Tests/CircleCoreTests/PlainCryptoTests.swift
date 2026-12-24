import Foundation
import Testing
@testable import CircleCore

/// The plain ciphers against Node's: RFC 7748 section 6.1 for the keys, and one sealed parcel.
struct PlainCryptoTests {
    private let crypto = PlainCrypto()
    private typealias V = CircleVectors

    @Test func keysAgree() throws {
        #expect(try crypto.publicKey(of: V.hostPrivate) == V.hostKey)
        #expect(try crypto.publicKey(of: V.guestPrivate) == V.guestKey)
        #expect(try crypto.agree(V.hostPrivate, with: V.guestKey) == V.shared)
        #expect(try crypto.agree(V.guestPrivate, with: V.hostKey) == V.shared)
    }

    @Test func sealedTextOpensAndDamageIsNoticed() throws {
        let key = crypto.random(32), nonce = crypto.random(12), extra = Data("extra".utf8)
        for length in [0, 1, 15, 16, 17, 63, 64, 65, 1_000] {
            let text = crypto.random(length), sealed = try crypto.seal(text, key: key, nonce: nonce, extra: extra)
            #expect(sealed.count == length + 16)
            #expect(try crypto.open(sealed, key: key, nonce: nonce, extra: extra) == text)
            var damaged = sealed
            damaged[damaged.startIndex + length / 2] ^= 1
            #expect(throws: CircleError.wrongKey) { try crypto.open(damaged, key: key, nonce: nonce, extra: extra) }
            #expect(throws: CircleError.wrongKey) { try crypto.open(sealed, key: key, nonce: nonce, extra: Data()) }
        }
    }
}
