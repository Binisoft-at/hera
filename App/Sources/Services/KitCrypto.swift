import CryptoKit
import Foundation
import HeraCore

/// Apple's own ciphers for CircleCore. Part of the system, so the app stays exempt from the export rules for encryption.
struct KitCrypto: CircleCrypto {
    func random(_ count: Int) -> Data {
        // A SymmetricKey is filled by the system's secure generator.
        SymmetricKey(size: SymmetricKeySize(bitCount: count * 8)).withUnsafeBytes { Data($0) }
    }

    func newPrivateKey() -> Data { Curve25519.KeyAgreement.PrivateKey().rawRepresentation }

    func publicKey(of privateKey: Data) throws -> Data { try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation }

    func agree(_ privateKey: Data, with publicKey: Data) throws -> Data {
        let own = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey), other = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey)
        return try own.sharedSecretFromKeyAgreement(with: other).withUnsafeBytes { Data($0) }
    }

    func derive(_ secret: Data, salt: Data, info: Data, length: Int) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: info, outputByteCount: length).withUnsafeBytes { Data($0) }
    }

    func seal(_ plain: Data, key: Data, nonce: Data, extra: Data) throws -> Data {
        let box = try ChaChaPoly.seal(plain, using: SymmetricKey(data: key), nonce: ChaChaPoly.Nonce(data: nonce), authenticating: extra)
        return box.ciphertext + box.tag
    }

    func open(_ sealed: Data, key: Data, nonce: Data, extra: Data) throws -> Data {
        guard sealed.count >= 16 else { throw CircleError.unreadable }
        do {
            let box = try ChaChaPoly.SealedBox(nonce: ChaChaPoly.Nonce(data: nonce), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
            return try ChaChaPoly.open(box, using: SymmetricKey(data: key), authenticating: extra)
        } catch {
            throw CircleError.wrongKey
        }
    }
}
