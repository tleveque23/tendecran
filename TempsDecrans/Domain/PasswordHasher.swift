import Foundation
import CommonCrypto
import Security

/// Hachage PBKDF2-SHA256 des mots de passe parents
nonisolated enum PasswordHasher {
    static let rounds: UInt32 = 120_000

    static func makeSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    static func hash(_ password: String, salt: Data) -> Data {
        var derived = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        let passwordBytes = [UInt8](password.utf8)
        passwordBytes.withUnsafeBufferPointer { pw in
            pw.baseAddress!.withMemoryRebound(to: CChar.self, capacity: pw.count) { pwPtr in
                _ = CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwPtr, pw.count,
                    saltBytes, saltBytes.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    rounds,
                    &derived, derived.count
                )
            }
        }
        return Data(derived)
    }

    static func verify(_ password: String, hash expected: Data, salt: Data) -> Bool {
        let computed = hash(password, salt: salt)
        guard computed.count == expected.count else { return false }
        // Comparaison à temps constant
        var diff: UInt8 = 0
        for (a, b) in zip(computed, expected) { diff |= a ^ b }
        return diff == 0
    }
}
