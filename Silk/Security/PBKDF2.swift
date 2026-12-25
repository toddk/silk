import CommonCrypto
import Foundation

enum PBKDF2Error: Error {
    case derivationFailed(status: Int32)
}

nonisolated enum PBKDF2 {
    static func deriveSHA256(
        password: Data,
        salt: Data,
        iterationCount: UInt32,
        outputByteCount: Int
    ) throws -> Data {
        var output = Data(count: outputByteCount)

        let status = output.withUnsafeMutableBytes { outputBytes in
            salt.withUnsafeBytes { saltBytes in
                password.withUnsafeBytes { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.bindMemory(to: Int8.self).baseAddress,
                        password.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterationCount,
                        outputBytes.bindMemory(to: UInt8.self).baseAddress,
                        outputByteCount
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            throw PBKDF2Error.derivationFailed(status: status)
        }

        return output
    }
}
