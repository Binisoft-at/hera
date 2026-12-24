import Foundation
@testable import CircleCore

/// X25519, ChaCha20-Poly1305 and HKDF-SHA256 in plain Swift, so the whole exchange runs on Linux without a dependency.
/// Slow and not hardened against timing: for tests only. Checked against RFC 7748, 8439 and 5869 in `PlainCryptoTests`.
struct PlainCrypto: CircleCrypto {
    func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: .min ... .max) }) }
    func newPrivateKey() -> Data { random(32) }
    func publicKey(of privateKey: Data) throws -> Data { X25519.multiply([UInt8](privateKey), [9] + [UInt8](repeating: 0, count: 31)) }
    func agree(_ privateKey: Data, with publicKey: Data) throws -> Data { X25519.multiply([UInt8](privateKey), [UInt8](publicKey)) }

    func derive(_ secret: Data, salt: Data, info: Data, length: Int) -> Data {
        let key = SHA2.hmac(secret, key: salt)
        var out = Data(), last = Data(), count: UInt8 = 1
        while out.count < length {
            last = SHA2.hmac(last + info + Data([count]), key: key)
            out += last
            count += 1
        }
        return Data(out.prefix(length))
    }

    func seal(_ plain: Data, key: Data, nonce: Data, extra: Data) throws -> Data {
        let text = ChaCha.apply(plain, key: key, nonce: nonce, counter: 1)
        return text + ChaCha.tag(text, key: key, nonce: nonce, extra: extra)
    }

    func open(_ sealed: Data, key: Data, nonce: Data, extra: Data) throws -> Data {
        guard sealed.count >= 16 else { throw CircleError.unreadable }
        let text = Data(sealed.dropLast(16))
        guard ChaCha.tag(text, key: key, nonce: nonce, extra: extra) == Data(sealed.suffix(16)) else { throw CircleError.wrongKey }
        return ChaCha.apply(text, key: key, nonce: nonce, counter: 1)
    }
}

enum X25519 {
    /// Numbers mod 2^255 - 19 as 16 limbs of 16 bits, as in TweetNaCl.
    private typealias Field = [Int64]

    private static func carry(_ o: inout Field) {
        for i in 0..<16 {
            o[i] += 1 << 16
            let c = o[i] >> 16
            if i < 15 { o[i + 1] += c - 1 } else { o[0] += 38 * (c - 1) }
            o[i] -= c << 16
        }
    }

    private static func add(_ a: Field, _ b: Field) -> Field { (0..<16).map { a[$0] + b[$0] } }
    private static func sub(_ a: Field, _ b: Field) -> Field { (0..<16).map { a[$0] - b[$0] } }

    private static func mul(_ a: Field, _ b: Field) -> Field {
        var t = [Int64](repeating: 0, count: 31)
        for i in 0..<16 { for j in 0..<16 { t[i + j] += a[i] * b[j] } }
        for i in 0..<15 { t[i] += 38 * t[i + 16] }
        var o = Array(t[0..<16])
        carry(&o); carry(&o)
        return o
    }

    private static func swap(_ a: inout Field, _ b: inout Field, _ yes: Bool) { if yes { Swift.swap(&a, &b) } }

    static func multiply(_ scalar: [UInt8], _ point: [UInt8]) -> Data {
        var z = scalar
        z[31] = (z[31] & 127) | 64
        z[0] &= 248
        var x: Field = (0..<16).map { Int64(point[2 * $0]) + Int64(point[2 * $0 + 1]) << 8 }
        x[15] &= 0x7fff
        let small: Field = [0xdb41, 1] + Field(repeating: 0, count: 14)
        var a: Field = [1] + Field(repeating: 0, count: 15), b = x, c = Field(repeating: 0, count: 16), d = a
        for i in stride(from: 254, through: 0, by: -1) {
            let r = (z[i >> 3] >> UInt8(i & 7)) & 1 == 1
            swap(&a, &b, r); swap(&c, &d, r)
            var e = add(a, c); a = sub(a, c); c = add(b, d); b = sub(b, d)
            d = mul(e, e)
            let f = mul(a, a)
            a = mul(c, a); c = mul(b, e)
            e = add(a, c); a = sub(a, c)
            b = mul(a, a); c = sub(d, f)
            a = mul(c, small); a = add(a, d)
            c = mul(c, a); a = mul(d, f); d = mul(b, x); b = mul(e, e)
            swap(&a, &b, r); swap(&c, &d, r)
        }
        var inverse = c
        for i in stride(from: 253, through: 0, by: -1) {
            inverse = mul(inverse, inverse)
            if i != 2, i != 4 { inverse = mul(inverse, c) }
        }
        return pack(mul(a, inverse))
    }

    private static func pack(_ n: Field) -> Data {
        var t = n
        carry(&t); carry(&t); carry(&t)
        for _ in 0..<2 {
            var m = Field(repeating: 0, count: 16)
            m[0] = t[0] - 0xffed
            for i in 1..<15 { m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1); m[i - 1] &= 0xffff }
            m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1)
            let borrow = (m[15] >> 16) & 1
            m[14] &= 0xffff
            if borrow == 0 { t = m }
        }
        return Data(t.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
    }
}

enum ChaCha {
    private static func words(_ data: Data) -> [UInt32] {
        let b = [UInt8](data)
        return stride(from: 0, to: b.count, by: 4).map { UInt32(b[$0]) | UInt32(b[$0 + 1]) << 8 | UInt32(b[$0 + 2]) << 16 | UInt32(b[$0 + 3]) << 24 }
    }

    static func block(key: Data, nonce: Data, counter: UInt32) -> [UInt8] {
        let start: [UInt32] = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574] + words(key) + [counter] + words(nonce)
        var s = start
        func quarter(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            func turn(_ x: UInt32, _ n: UInt32) -> UInt32 { x << n | x >> (32 - n) }
            s[a] &+= s[b]; s[d] = turn(s[d] ^ s[a], 16)
            s[c] &+= s[d]; s[b] = turn(s[b] ^ s[c], 12)
            s[a] &+= s[b]; s[d] = turn(s[d] ^ s[a], 8)
            s[c] &+= s[d]; s[b] = turn(s[b] ^ s[c], 7)
        }
        for _ in 0..<10 {
            quarter(0, 4, 8, 12); quarter(1, 5, 9, 13); quarter(2, 6, 10, 14); quarter(3, 7, 11, 15)
            quarter(0, 5, 10, 15); quarter(1, 6, 11, 12); quarter(2, 7, 8, 13); quarter(3, 4, 9, 14)
        }
        return zip(s, start).flatMap { pair -> [UInt8] in
            let v = pair.0 &+ pair.1
            return [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v >> 16), UInt8(truncatingIfNeeded: v >> 24)]
        }
    }

    static func apply(_ data: Data, key: Data, nonce: Data, counter: UInt32) -> Data {
        var out = [UInt8](data)
        for start in stride(from: 0, to: out.count, by: 64) {
            let stream = block(key: key, nonce: nonce, counter: counter + UInt32(start / 64))
            for i in start..<min(start + 64, out.count) { out[i] ^= stream[i - start] }
        }
        return Data(out)
    }

    static func tag(_ text: Data, key: Data, nonce: Data, extra: Data) -> Data {
        func padded(_ d: Data) -> Data { d + Data(count: (16 - d.count % 16) % 16) }
        func length(_ d: Data) -> Data { Data(Data.bigEndian(UInt64(d.count), bytes: 8).reversed()) }
        return poly(padded(extra) + padded(text) + length(extra) + length(text), key: Array(block(key: key, nonce: nonce, counter: 0).prefix(32)))
    }

    /// Poly1305 with limbs of 8 bits: easy to follow, fast enough for a test.
    static func poly(_ data: Data, key: [UInt8]) -> Data {
        var r = key[0..<16].map { UInt32($0) } + [0]
        for i in [3, 7, 11, 15] { r[i] &= 15 }
        for i in [4, 8, 12] { r[i] &= 252 }
        var h = [UInt32](repeating: 0, count: 17)
        func add(_ c: [UInt32]) {
            var u: UInt32 = 0
            for j in 0..<17 { u += h[j] + c[j]; h[j] = u & 255; u >>= 8 }
        }
        let bytes = [UInt8](data)
        for start in stride(from: 0, to: bytes.count, by: 16) {
            let part = bytes[start..<min(start + 16, bytes.count)].map { UInt32($0) }
            add(part + [1] + [UInt32](repeating: 0, count: 16 - part.count))
            var x = [UInt32](repeating: 0, count: 17)
            for i in 0..<17 { for j in 0..<17 { x[i] += h[j] * (j <= i ? r[i - j] : 320 * r[i + 17 - j]) } }
            var u: UInt32 = 0
            for j in 0..<16 { u += x[j]; h[j] = u & 255; u >>= 8 }
            u += x[16]; h[16] = u & 3
            u = 5 * (u >> 2)
            for j in 0..<16 { u += h[j]; h[j] = u & 255; u >>= 8 }
            h[16] += u
        }
        let before = h
        add([5] + [UInt32](repeating: 0, count: 15) + [252])
        if h[16] >> 7 & 1 == 1 { h = before }
        add(key[16..<32].map { UInt32($0) } + [0])
        return Data(h[0..<16].map { UInt8(truncatingIfNeeded: $0) })
    }
}

enum SHA2 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hash(_ data: Data) -> Data {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var m = [UInt8](data) + [0x80]
        while m.count % 64 != 56 { m.append(0) }
        m += [UInt8](Data.bigEndian(UInt64(data.count * 8), bytes: 8))
        func turn(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }
        for start in stride(from: 0, to: m.count, by: 64) {
            var w = (0..<16).map { i in m[(start + 4 * i)..<(start + 4 * i + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) } }
            for i in 16..<64 {
                let a = turn(w[i - 15], 7) ^ turn(w[i - 15], 18) ^ w[i - 15] >> 3, b = turn(w[i - 2], 17) ^ turn(w[i - 2], 19) ^ w[i - 2] >> 10
                w.append(w[i - 16] &+ a &+ w[i - 7] &+ b)
            }
            var v = h
            for i in 0..<64 {
                let e = turn(v[4], 6) ^ turn(v[4], 11) ^ turn(v[4], 25), choice = (v[4] & v[5]) ^ (~v[4] & v[6])
                let t = v[7] &+ e &+ choice &+ k[i] &+ w[i]
                let a = turn(v[0], 2) ^ turn(v[0], 13) ^ turn(v[0], 22), most = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2])
                v = [t &+ a &+ most, v[0], v[1], v[2], v[3] &+ t, v[4], v[5], v[6]]
            }
            for i in 0..<8 { h[i] &+= v[i] }
        }
        return h.reduce(Data()) { $0 + Data.bigEndian(UInt64($1), bytes: 4) }
    }

    static func hmac(_ data: Data, key: Data) -> Data {
        let k = (key.count > 64 ? hash(key) : key), full = k + Data(count: 64 - k.count)
        return hash(Data(full.map { $0 ^ 0x5c }) + hash(Data(full.map { $0 ^ 0x36 }) + data))
    }
}
