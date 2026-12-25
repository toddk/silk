import CryptoKit
import Foundation
import Security

enum SilkCryptoError: Error, Equatable {
    case invalidIterationCount
    case randomGenerationFailed(status: Int32)
    case invalidContainer
    case unsupportedVersion
    case unsupportedKeyDerivation
    case messageTooLarge
    case authenticationFailed
    case invalidUTF8
}

nonisolated struct SilkCryptoConfiguration: Sendable {
    static let minimumIterationCount: UInt32 = 100_000
    static let maximumIterationCount: UInt32 = 2_000_000
    static let defaultIterationCount: UInt32 = 600_000
    static let standard = SilkCryptoConfiguration(validatedIterationCount: defaultIterationCount)

    let iterationCount: UInt32

    init(iterationCount: UInt32) throws {
        guard Self.minimumIterationCount ... Self.maximumIterationCount ~= iterationCount else {
            throw SilkCryptoError.invalidIterationCount
        }
        self.iterationCount = iterationCount
    }

    private init(validatedIterationCount: UInt32) {
        iterationCount = validatedIterationCount
    }
}

nonisolated struct SilkSealedMessage: Equatable, Sendable {
    let container: Data
    let embeddingSeed: Data
}

nonisolated struct SilkOpenedMessage: Equatable, Sendable {
    let plaintext: String
    let embeddingSeed: Data
}

nonisolated struct SilkContainerExtractionPreparation: Equatable, Sendable {
    let containerByteCount: Int
    let embeddingSeed: Data
}

nonisolated struct SilkCryptoService: Sendable {
    nonisolated static let bootstrapHeaderByteCount = 42
    nonisolated static let containerOverheadByteCount = bootstrapHeaderByteCount + 16
    private enum Format {
        static let magic = Data([0x53, 0x49, 0x4C, 0x4B])
        static let version: UInt8 = 1
        static let pbkdf2SHA256: UInt8 = 1
        static let saltByteCount = 16
        static let nonceByteCount = 12
        static let tagByteCount = 16
        static let headerByteCount = SilkCryptoService.bootstrapHeaderByteCount
        static let maximumCiphertextByteCount = 16 * 1_024 * 1_024
    }

    private let configuration: SilkCryptoConfiguration
    private let passphrasePolicy: PassphrasePolicy

    init(
        configuration: SilkCryptoConfiguration = .standard,
        passphrasePolicy: PassphrasePolicy = PassphrasePolicy()
    ) {
        self.configuration = configuration
        self.passphrasePolicy = passphrasePolicy
    }

    func seal(_ plaintext: String, passphrase: String) throws -> SilkSealedMessage {
        let validatedPassphrase = try passphrasePolicy.validate(passphrase)
        let plaintextData = Data(plaintext.utf8)

        guard plaintextData.count <= Format.maximumCiphertextByteCount else {
            throw SilkCryptoError.messageTooLarge
        }

        let salt = try randomData(byteCount: Format.saltByteCount)
        let nonceData = try randomData(byteCount: Format.nonceByteCount)
        let keys = try deriveKeys(
            passphrase: validatedPassphrase,
            salt: salt,
            iterationCount: configuration.iterationCount
        )

        let header = try makeHeader(
            iterationCount: configuration.iterationCount,
            salt: salt,
            nonce: nonceData,
            ciphertextByteCount: plaintextData.count
        )
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealedBox = try AES.GCM.seal(
            plaintextData,
            using: keys.encryptionKey,
            nonce: nonce,
            authenticating: header
        )

        var container = header
        container.append(sealedBox.ciphertext)
        container.append(sealedBox.tag)

        return SilkSealedMessage(
            container: container,
            embeddingSeed: keys.embeddingSeed
        )
    }

    // This checks the public framing only. Authentication still requires open().
    func declaredContainerByteCount(from bootstrapHeader: Data) throws -> Int {
        guard bootstrapHeader.count == Format.headerByteCount else {
            throw SilkCryptoError.invalidContainer
        }
        let parsed = try parseHeader(from: bootstrapHeader)
        return Self.containerOverheadByteCount + parsed.ciphertextByteCount
    }

    func prepareExtraction(
        from bootstrapHeader: Data,
        passphrase: String
    ) throws -> SilkContainerExtractionPreparation {
        guard bootstrapHeader.count == Format.headerByteCount else {
            throw SilkCryptoError.invalidContainer
        }

        let validatedPassphrase = try passphrasePolicy.validate(passphrase)
        let parsed = try parseHeader(from: bootstrapHeader)
        let keys = try deriveKeys(
            passphrase: validatedPassphrase,
            salt: parsed.salt,
            iterationCount: parsed.iterationCount
        )
        return SilkContainerExtractionPreparation(
            containerByteCount: Self.containerOverheadByteCount + parsed.ciphertextByteCount,
            embeddingSeed: keys.embeddingSeed
        )
    }

    func open(_ container: Data, passphrase: String) throws -> SilkOpenedMessage {
        let validatedPassphrase = try passphrasePolicy.validate(passphrase)
        let parsed = try parseHeader(from: container)
        let ciphertextStart = Format.headerByteCount
        let ciphertextEnd = ciphertextStart + parsed.ciphertextByteCount
        let tagEnd = ciphertextEnd + Format.tagByteCount
        guard tagEnd == container.count else {
            throw SilkCryptoError.invalidContainer
        }

        let keys = try deriveKeys(
            passphrase: validatedPassphrase,
            salt: parsed.salt,
            iterationCount: parsed.iterationCount
        )
        let ciphertext = container[ciphertextStart ..< ciphertextEnd]
        let tag = container[ciphertextEnd ..< tagEnd]

        do {
            let nonce = try AES.GCM.Nonce(data: parsed.nonce)
            let sealedBox = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: ciphertext,
                tag: tag
            )
            let plaintextData = try AES.GCM.open(
                sealedBox,
                using: keys.encryptionKey,
                authenticating: parsed.header
            )

            guard let plaintext = String(data: plaintextData, encoding: .utf8) else {
                throw SilkCryptoError.invalidUTF8
            }

            return SilkOpenedMessage(
                plaintext: plaintext,
                embeddingSeed: keys.embeddingSeed
            )
        } catch let error as SilkCryptoError {
            throw error
        } catch {
            throw SilkCryptoError.authenticationFailed
        }
    }

    private func deriveKeys(
        passphrase: ValidatedPassphrase,
        salt: Data,
        iterationCount: UInt32
    ) throws -> (encryptionKey: SymmetricKey, embeddingSeed: Data) {
        guard SilkCryptoConfiguration.minimumIterationCount ... SilkCryptoConfiguration.maximumIterationCount
                ~= iterationCount else {
            throw SilkCryptoError.invalidIterationCount
        }

        let masterKeyData = try PBKDF2.deriveSHA256(
            password: passphrase.utf8Data,
            salt: salt,
            iterationCount: iterationCount,
            outputByteCount: 32
        )
        let masterKey = SymmetricKey(data: masterKeyData)
        let encryptionKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            info: Data("Silk encryption v1".utf8),
            outputByteCount: 32
        )
        let embeddingKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            info: Data("Silk embedding v1".utf8),
            outputByteCount: 32
        )
        let embeddingSeed = embeddingKey.withUnsafeBytes { Data($0) }

        return (encryptionKey, embeddingSeed)
    }

    private func makeHeader(
        iterationCount: UInt32,
        salt: Data,
        nonce: Data,
        ciphertextByteCount: Int
    ) throws -> Data {
        guard salt.count == Format.saltByteCount,
              nonce.count == Format.nonceByteCount,
              ciphertextByteCount <= Format.maximumCiphertextByteCount,
              let ciphertextLength = UInt32(exactly: ciphertextByteCount) else {
            throw SilkCryptoError.invalidContainer
        }

        var header = Format.magic
        header.append(Format.version)
        header.append(Format.pbkdf2SHA256)
        header.appendBigEndian(iterationCount)
        header.append(salt)
        header.append(nonce)
        header.appendBigEndian(ciphertextLength)

        return header
    }

    private func parseHeader(from container: Data) throws -> (
        header: Data,
        iterationCount: UInt32,
        salt: Data,
        nonce: Data,
        ciphertextByteCount: Int
    ) {
        guard container.count >= Format.headerByteCount else {
            throw SilkCryptoError.invalidContainer
        }

        var cursor = DataCursor(data: container)
        guard try cursor.readData(count: Format.magic.count) == Format.magic else {
            throw SilkCryptoError.invalidContainer
        }
        guard try cursor.readByte() == Format.version else {
            throw SilkCryptoError.unsupportedVersion
        }
        guard try cursor.readByte() == Format.pbkdf2SHA256 else {
            throw SilkCryptoError.unsupportedKeyDerivation
        }

        let iterationCount = try cursor.readUInt32()
        guard SilkCryptoConfiguration.minimumIterationCount ... SilkCryptoConfiguration.maximumIterationCount
                ~= iterationCount else {
            throw SilkCryptoError.invalidIterationCount
        }

        let salt = try cursor.readData(count: Format.saltByteCount)
        let nonce = try cursor.readData(count: Format.nonceByteCount)
        let ciphertextLength = try cursor.readUInt32()
        guard ciphertextLength <= Format.maximumCiphertextByteCount else {
            throw SilkCryptoError.messageTooLarge
        }

        let header = container.prefix(Format.headerByteCount)
        return (
            Data(header),
            iterationCount,
            salt,
            nonce,
            Int(ciphertextLength)
        )
    }

    private func randomData(byteCount: Int) throws -> Data {
        var data = Data(count: byteCount)
        let status = data.withUnsafeMutableBytes { bytes in
            guard let baseAddress = bytes.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, byteCount, baseAddress)
        }

        guard status == errSecSuccess else {
            throw SilkCryptoError.randomGenerationFailed(status: status)
        }
        return data
    }
}

nonisolated private struct DataCursor {
    let data: Data
    private(set) var offset = 0

    mutating func readByte() throws -> UInt8 {
        guard offset < data.count else {
            throw SilkCryptoError.invalidContainer
        }
        defer { offset += 1 }
        return data[offset]
    }

    mutating func readData(count: Int) throws -> Data {
        guard count >= 0, offset <= data.count - count else {
            throw SilkCryptoError.invalidContainer
        }
        defer { offset += count }
        return data[offset ..< offset + count]
    }

    mutating func readUInt32() throws -> UInt32 {
        let bytes = try readData(count: MemoryLayout<UInt32>.size)
        return bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

private extension Data {
    nonisolated mutating func appendBigEndian(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }
}
