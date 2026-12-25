import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Silk

struct PassphrasePolicyTests {
    private let policy = PassphrasePolicy()

    @Test func acceptsLongPassphraseAndNormalizesUnicode() throws {
        let decomposed = "Cafe\u{301} has five random words today"
        let result = try policy.validate(decomposed)

        #expect(result.normalizedValue == "Café has five random words today")
    }

    @Test func rejectsShortPassphrase() {
        #expect(throws: PassphrasePolicyError.tooShort(minimum: 16)) {
            try policy.validate("too short")
        }
    }

    @Test func rejectsSurroundingWhitespace() {
        #expect(throws: PassphrasePolicyError.surroundingWhitespace) {
            try policy.validate(" five random words belong right here")
        }
    }

    @Test func rejectsPassphraseOverMaximumLength() {
        let passphrase = String(repeating: "a", count: 129)

        #expect(throws: PassphrasePolicyError.tooLong(maximum: 128)) {
            try policy.validate(passphrase)
        }
    }
}

struct SilkCryptoServiceTests {
    private let passphrase = "correct horse battery staple silk"
    private let otherPassphrase = "another valid passphrase for testing"

    @Test func roundTripPreservesUTF8AndEmbeddingSeed() throws {
        let service = try makeService()
        let plaintext = "Meet at 21:00 — bring café ☕️"

        let sealed = try service.seal(plaintext, passphrase: passphrase)
        let opened = try service.open(sealed.container, passphrase: passphrase)

        #expect(opened.plaintext == plaintext)
        #expect(opened.embeddingSeed == sealed.embeddingSeed)
        #expect(opened.embeddingSeed.count == 32)
        #expect(!sealed.container.contains(Data(plaintext.utf8)))
    }

    @Test func wrongPassphraseFailsAuthentication() throws {
        let service = try makeService()
        let sealed = try service.seal("classified", passphrase: passphrase)

        #expect(throws: SilkCryptoError.authenticationFailed) {
            try service.open(sealed.container, passphrase: otherPassphrase)
        }
    }

    @Test func tamperedCiphertextFailsAuthentication() throws {
        let service = try makeService()
        let sealed = try service.seal("classified", passphrase: passphrase)
        var tampered = sealed.container
        tampered[42] ^= 0x01

        #expect(throws: SilkCryptoError.authenticationFailed) {
            try service.open(tampered, passphrase: passphrase)
        }
    }

    @Test func unsupportedVersionIsRejectedBeforeKeyDerivation() throws {
        let service = try makeService()
        let sealed = try service.seal("classified", passphrase: passphrase)
        var unsupported = sealed.container
        unsupported[4] = 2

        #expect(throws: SilkCryptoError.unsupportedVersion) {
            try service.open(unsupported, passphrase: passphrase)
        }
    }

    @Test func excessiveWorkFactorIsRejectedBeforeKeyDerivation() throws {
        let service = try makeService()
        let sealed = try service.seal("classified", passphrase: passphrase)
        var hostile = sealed.container
        hostile.replaceSubrange(6 ..< 10, with: [0xFF, 0xFF, 0xFF, 0xFF])

        #expect(throws: SilkCryptoError.invalidIterationCount) {
            try service.open(hostile, passphrase: passphrase)
        }
    }

    @Test func inconsistentLengthIsRejected() throws {
        let service = try makeService()
        let sealed = try service.seal("classified", passphrase: passphrase)
        var truncated = sealed.container
        truncated.removeLast()

        #expect(throws: SilkCryptoError.invalidContainer) {
            try service.open(truncated, passphrase: passphrase)
        }
    }

    @Test func encryptionUsesFreshRandomness() throws {
        let service = try makeService()

        let first = try service.seal("same message", passphrase: passphrase)
        let second = try service.seal("same message", passphrase: passphrase)

        #expect(first.container != second.container)
        #expect(first.embeddingSeed != second.embeddingSeed)
    }

    private func makeService() throws -> SilkCryptoService {
        let configuration = try SilkCryptoConfiguration(
            iterationCount: SilkCryptoConfiguration.minimumIterationCount
        )
        return SilkCryptoService(configuration: configuration)
    }
}

struct SilkLSBEmbeddingServiceTests {
    private let service = SilkLSBEmbeddingService()
    private let bootstrapByteCount = SilkCryptoService.bootstrapHeaderByteCount

    @Test func exactCapacityRoundTripAndOversizedPayloadRejection() throws {
        let source = try makeBuffer(width: 12, height: 12)
        let exactCapacity = service.capacity(of: source).payloadByteCount
        let container = Data((0 ..< exactCapacity).map { UInt8($0 % 251) })
        let seed = Data(repeating: 0x5A, count: 32)

        let embedded = try service.embed(
            container,
            bootstrapByteCount: bootstrapByteCount,
            seed: seed,
            in: source
        )
        let bootstrap = try service.extractBootstrap(
            byteCount: bootstrapByteCount,
            from: embedded
        )
        let body = try service.extractBody(
            byteCount: container.count - bootstrapByteCount,
            bootstrapByteCount: bootstrapByteCount,
            seed: seed,
            from: embedded
        )

        #expect(bootstrap + body == container)

        let oversized = container + Data([0])
        #expect(throws: SilkEmbeddingError.insufficientCapacity(
            requiredBits: oversized.count * 8,
            availableBits: source.eligibleChannelCount
        )) {
            try service.embed(
                oversized,
                bootstrapByteCount: bootstrapByteCount,
                seed: seed,
                in: source
            )
        }
    }

    @Test func embeddingIsDeterministicAndSeedChangesBodyLocations() throws {
        let source = try makeBuffer(width: 16, height: 16, colorByte: 0)
        let header = Data(repeating: 0, count: bootstrapByteCount)
        let body = Data(repeating: 0xFF, count: 8)
        let container = header + body
        let firstSeed = Data(repeating: 1, count: 32)
        let secondSeed = Data(repeating: 2, count: 32)

        let first = try service.embed(
            container,
            bootstrapByteCount: bootstrapByteCount,
            seed: firstSeed,
            in: source
        )
        let repeated = try service.embed(
            container,
            bootstrapByteCount: bootstrapByteCount,
            seed: firstSeed,
            in: source
        )
        let second = try service.embed(
            container,
            bootstrapByteCount: bootstrapByteCount,
            seed: secondSeed,
            in: source
        )

        #expect(first == repeated)
        #expect(first != second)
    }

    @Test func embeddingPreservesSourceAndAlphaChannels() throws {
        let source = try makeBuffer(
            width: 16,
            height: 16,
            colorByte: 0xAA,
            alphaByte: 0x7F
        )
        let original = source
        let container = Data(repeating: 0xFF, count: 50)

        let embedded = try service.embed(
            container,
            bootstrapByteCount: bootstrapByteCount,
            seed: Data(repeating: 3, count: 32),
            in: source
        )

        #expect(source == original)
        for pixelOffset in stride(from: 3, to: embedded.pixels.count, by: 4) {
            #expect(embedded.pixels[pixelOffset] == 0x7F)
        }
    }

    @Test func malformedPixelBuffersAndInvalidEmbeddingInputsAreRejected() throws {
        #expect(throws: RGBA8PixelBufferError.invalidDimensions) {
            try RGBA8PixelBuffer(width: 0, height: 1, pixels: Data())
        }
        #expect(throws: RGBA8PixelBufferError.invalidPixelData) {
            try RGBA8PixelBuffer(
                width: 2,
                height: 2,
                pixels: Data(repeating: 0, count: 15)
            )
        }
        #expect(throws: RGBA8PixelBufferError.invalidPixelData) {
            try RGBA8PixelBuffer(width: Int.max, height: 2, pixels: Data())
        }

        let source = try makeBuffer(width: 12, height: 12)
        #expect(throws: SilkEmbeddingError.invalidSeed) {
            try service.embed(
                Data(repeating: 0, count: bootstrapByteCount),
                bootstrapByteCount: bootstrapByteCount,
                seed: Data(),
                in: source
            )
        }
        #expect(throws: SilkEmbeddingError.invalidBootstrapLength) {
            try service.extractBootstrap(byteCount: 0, from: source)
        }
    }

    @Test func sealedMessageSurvivesImageRoundTrip() throws {
        let crypto = try makeCryptoService()
        let passphrase = "correct horse battery staple silk"
        let plaintext = "Meet at 21:00 — bring café ☕️"
        let source = try makeBuffer(width: 32, height: 32)
        let sealed = try crypto.seal(plaintext, passphrase: passphrase)

        let embedded = try service.embed(
            sealed.container,
            bootstrapByteCount: bootstrapByteCount,
            seed: sealed.embeddingSeed,
            in: source
        )
        let bootstrap = try service.extractBootstrap(
            byteCount: bootstrapByteCount,
            from: embedded
        )
        let preparation = try crypto.prepareExtraction(
            from: bootstrap,
            passphrase: passphrase
        )
        let body = try service.extractBody(
            byteCount: preparation.containerByteCount - bootstrapByteCount,
            bootstrapByteCount: bootstrapByteCount,
            seed: preparation.embeddingSeed,
            from: embedded
        )
        let opened = try crypto.open(bootstrap + body, passphrase: passphrase)

        #expect(opened.plaintext == plaintext)
    }

    @Test func embeddedBodyTamperingFailsAuthentication() throws {
        let crypto = try makeCryptoService()
        let passphrase = "correct horse battery staple silk"
        let source = try makeBuffer(width: 32, height: 32, colorByte: 0)
        let sealed = try crypto.seal("classified", passphrase: passphrase)
        var embedded = try service.embed(
            sealed.container,
            bootstrapByteCount: bootstrapByteCount,
            seed: sealed.embeddingSeed,
            in: source
        )

        let bootstrapBits = bootstrapByteCount * 8
        let changedBodyChannel = (bootstrapBits ..< embedded.eligibleChannelCount).first {
            embedded[eligibleChannel: $0] != source[eligibleChannel: $0]
        }
        let channel = try #require(changedBodyChannel)
        embedded[eligibleChannel: channel] ^= 1

        let bootstrap = try service.extractBootstrap(
            byteCount: bootstrapByteCount,
            from: embedded
        )
        let preparation = try crypto.prepareExtraction(
            from: bootstrap,
            passphrase: passphrase
        )
        let body = try service.extractBody(
            byteCount: preparation.containerByteCount - bootstrapByteCount,
            bootstrapByteCount: bootstrapByteCount,
            seed: preparation.embeddingSeed,
            from: embedded
        )

        #expect(throws: SilkCryptoError.authenticationFailed) {
            try crypto.open(bootstrap + body, passphrase: passphrase)
        }
    }

    @Test func hostileOrTruncatedBootstrapHeadersAreRejected() throws {
        let crypto = try makeCryptoService()
        let passphrase = "correct horse battery staple silk"
        let sealed = try crypto.seal("classified", passphrase: passphrase)
        let header = sealed.container.prefix(bootstrapByteCount)

        #expect(throws: SilkCryptoError.invalidContainer) {
            try crypto.prepareExtraction(
                from: header.dropLast(),
                passphrase: passphrase
            )
        }

        var hostile = Data(header)
        hostile.replaceSubrange(38 ..< 42, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: SilkCryptoError.messageTooLarge) {
            try crypto.prepareExtraction(from: hostile, passphrase: passphrase)
        }
    }

    private func makeBuffer(
        width: Int,
        height: Int,
        colorByte: UInt8 = 0xAA,
        alphaByte: UInt8 = 0xFF
    ) throws -> RGBA8PixelBuffer {
        var pixels = Data()
        pixels.reserveCapacity(width * height * 4)

        for _ in 0 ..< width * height {
            pixels.append(colorByte)
            pixels.append(colorByte)
            pixels.append(colorByte)
            pixels.append(alphaByte)
        }

        return try RGBA8PixelBuffer(width: width, height: height, pixels: pixels)
    }

    private func makeCryptoService() throws -> SilkCryptoService {
        let configuration = try SilkCryptoConfiguration(
            iterationCount: SilkCryptoConfiguration.minimumIterationCount
        )
        return SilkCryptoService(configuration: configuration)
    }
}

@MainActor
struct RevealImportTests {
    private let passphrase = "correct horse battery staple silk"
    private let codec = SilkPNGCodec()

    @Test(arguments: RevealDuration.allCases)
    func releaseHidesTextAndDeadlineRequiresFreshPassphrase(_ duration: RevealDuration) async throws {
        let model = RevealModel()
        await model.importPhoto { try makeSilkPNG() }
        let before = ContinuousClock.now
        try #require(await model.reveal(passphrase: passphrase, duration: duration))
        let deadline = try #require(model.expiration)
        let interval = Duration.seconds(duration.rawValue)
        #expect(deadline >= before.advanced(by: interval))
        #expect(deadline <= ContinuousClock.now.advanced(by: interval))
        #expect(model.visibleMessage(holding: false) == nil)
        #expect(model.visibleMessage(holding: true) == "é")
        #expect(model.visibleMessage(holding: false) == nil)
        #expect(model.visibleMessage(holding: true, now: deadline) == nil)

        model.expireIfNeeded(now: deadline)
        #expect(model.revealedMessage == nil)
        #expect(model.expiration == nil)
        #expect(model.importedPhoto != nil)
        #expect(model.revealErrorMessage != nil)
        #expect(await model.reveal(passphrase: passphrase))
        #expect(model.visibleMessage(holding: true) == "é")
    }

    @Test func backAndStartOverClearTheRevealedMessage() async throws {
        let model = RevealModel()
        await model.importPhoto { try makeSilkPNG() }
        try #require(await model.reveal(passphrase: passphrase))
        model.clearRevealedMessage()
        #expect(model.visibleMessage(holding: true) == nil)
        #expect(model.expiration == nil)
        #expect(model.importedPhoto != nil)
        try #require(await model.reveal(passphrase: passphrase))
        model.reset()
        #expect(model.importedPhoto == nil)
        #expect(model.revealedMessage == nil)
        #expect(model.expiration == nil)
    }

    @Test func discardedRevealCannotRestorePlaintext() async throws {
        let model = RevealModel()
        await model.importPhoto { try makeSilkPNG() }
        let reveal = Task.immediate { @MainActor in
            await model.reveal(passphrase: passphrase)
        }
        #expect(model.isRevealing)
        model.reset()
        #expect(await reveal.value == false)
        #expect(model.revealedMessage == nil)
        #expect(model.expiration == nil)
        #expect(!model.isRevealing)
    }

    @Test func exactCapacityImageCanBeImportedAndRevealed() async throws {
        let model = RevealModel()
        let png = try makeSilkPNG()
        await model.importPhoto { png }

        #expect(model.importedPhoto?.pngData == png)
        #expect(model.importErrorMessage == nil)
        #expect(model.revealedMessage == nil)
        #expect(await model.reveal(passphrase: passphrase))
        #expect(model.revealedMessage == "é")
    }

    @Test func ordinaryPNGReplacesPreviouslyRevealedSelectionWithError() async throws {
        let model = RevealModel()
        await model.importPhoto { try makeSilkPNG() }
        #expect(await model.reveal(passphrase: passphrase))

        let ordinary = try codec.encode(makeBuffer())
        await model.importPhoto { ordinary }
        #expect(model.importErrorMessage != nil)
        #expect(model.importedPhoto == nil)
        #expect(model.revealedMessage == nil)
        #expect(!model.isImporting)
    }

    @Test func tooSmallForHeaderIsRejectedAtImport() async throws {
        let model = RevealModel()
        let tiny = try codec.encode(makeBuffer(height: 1))
        await model.importPhoto { tiny }
        #expect(model.importedPhoto == nil)
        #expect(model.importErrorMessage != nil)
    }

    @Test func unsupportedOrImpossibleHeadersAreRejectedAtImport() async throws {
        let model = RevealModel()
        let changes: [(Int, UInt8)] = [
            (4, 2),     // Unsupported container version
            (5, 2),     // Unsupported key derivation
            (6, 0xFF),  // Excessive iteration count
            (41, 3)     // Declared ciphertext exceeds image capacity by one byte
        ]
        for (offset, byte) in changes {
            let png = try makeSilkPNG { $0[offset] = byte }
            await model.importPhoto { png }
            #expect(model.importedPhoto == nil, "Invalid header at byte \(offset)")
            #expect(model.importErrorMessage != nil)
        }
    }

    @Test func cancelledReplacementClearsPreviousSelection() async throws {
        let model = RevealModel()
        let png = try makeSilkPNG()
        await model.importPhoto { png }
        #expect(model.importedPhoto != nil)

        await model.importPhoto {
            #expect(model.importedPhoto == nil)
            throw CancellationError()
        }
        #expect(model.importedPhoto == nil)
        #expect(model.importErrorMessage == nil)
        #expect(!model.isImporting)
    }

    @Test func validHeaderDoesNotAuthenticateModifiedBody() async throws {
        let model = RevealModel()
        let png = try makeSilkPNG { $0[SilkCryptoService.bootstrapHeaderByteCount] ^= 1 }
        await model.importPhoto { png }
        #expect(model.importedPhoto != nil)
        #expect(await model.reveal(passphrase: passphrase) == false)
        #expect(model.revealErrorMessage != nil)
        #expect(model.revealedMessage == nil)
    }

    private func makeBuffer(height: Int = 10) throws -> RGBA8PixelBuffer {
        try RGBA8PixelBuffer(
            width: 16,
            height: height,
            pixels: Data(repeating: 255, count: 16 * height * 4)
        )
    }

    private func makeSilkPNG(modify: (inout Data) -> Void = { _ in }) throws -> Data {
        // 160 pixels hold exactly the v1 overhead plus two UTF-8 bytes.
        let configuration = try SilkCryptoConfiguration(
            iterationCount: SilkCryptoConfiguration.minimumIterationCount
        )
        let sealed = try SilkCryptoService(configuration: configuration)
            .seal("é", passphrase: passphrase)
        var container = sealed.container
        modify(&container)
        let embedded = try SilkLSBEmbeddingService().embed(
            container,
            bootstrapByteCount: SilkCryptoService.bootstrapHeaderByteCount,
            seed: sealed.embeddingSeed,
            in: makeBuffer()
        )
        return try codec.encode(embedded)
    }
}

struct SilkPNGCodecTests {
    private let codec = SilkPNGCodec()

    @Test func opaquePixelBufferSurvivesPNGRoundTripExactly() throws {
        let original = try makePatternBuffer(width: 8, height: 8)

        let pngData = try codec.encode(original)
        let decoded = try codec.decode(pngData)

        #expect(pngData.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(decoded == original)
    }

    @Test func encryptedPayloadSurvivesPNGRoundTrip() throws {
        let configuration = try SilkCryptoConfiguration(
            iterationCount: SilkCryptoConfiguration.minimumIterationCount
        )
        let crypto = SilkCryptoService(configuration: configuration)
        let embedding = SilkLSBEmbeddingService()
        let passphrase = "correct horse battery staple silk"
        let plaintext = "PNG transport preserves this payload"
        let source = try makePatternBuffer(width: 32, height: 32)
        let sealed = try crypto.seal(plaintext, passphrase: passphrase)
        let embedded = try embedding.embed(
            sealed.container,
            bootstrapByteCount: SilkCryptoService.bootstrapHeaderByteCount,
            seed: sealed.embeddingSeed,
            in: source
        )

        let pngData = try codec.encode(embedded)
        let transfer = SilkPNGTransfer(pngData: pngData)
        #expect(transfer.pngData == pngData)

        let decoded = try codec.decode(transfer.pngData)
        let header = try embedding.extractBootstrap(
            byteCount: SilkCryptoService.bootstrapHeaderByteCount,
            from: decoded
        )
        let preparation = try crypto.prepareExtraction(
            from: header,
            passphrase: passphrase
        )
        let body = try embedding.extractBody(
            byteCount: preparation.containerByteCount
                - SilkCryptoService.bootstrapHeaderByteCount,
            bootstrapByteCount: SilkCryptoService.bootstrapHeaderByteCount,
            seed: preparation.embeddingSeed,
            from: decoded
        )
        let opened = try crypto.open(header + body, passphrase: passphrase)

        #expect(opened.plaintext == plaintext)

        let receiver = SilkMessageRevealService(crypto: crypto)
        #expect(
            try receiver.revealMessage(in: transfer.pngData, passphrase: passphrase)
                == plaintext
        )
        #expect(throws: SilkCryptoError.authenticationFailed) {
            try receiver.revealMessage(
                in: transfer.pngData,
                passphrase: "another correct horse battery staple"
            )
        }
        #expect(source != embedded)
    }

    @Test func ordinaryPNGIsRejectedAsUnsupportedSilkImage() throws {
        let configuration = try SilkCryptoConfiguration(
            iterationCount: SilkCryptoConfiguration.minimumIterationCount
        )
        let receiver = SilkMessageRevealService(
            crypto: SilkCryptoService(configuration: configuration)
        )
        let pngData = try codec.encode(makePatternBuffer(width: 32, height: 32))

        #expect(throws: SilkCryptoError.invalidContainer) {
            try receiver.revealMessage(
                in: pngData,
                passphrase: "correct horse battery staple silk"
            )
        }
    }

    @Test func photoNormalizationAcceptsJPEGAndProducesCanonicalPNG() throws {
        let source = try makePatternBuffer(width: 8, height: 8)
        let jpegData = try makeJPEG(from: source)

        let normalized = try codec.normalizeImage(jpegData)
        let pngData = try codec.encode(normalized)
        let decodedPNG = try codec.decode(pngData)

        #expect(normalized.width == source.width)
        #expect(normalized.height == source.height)
        #expect(stride(from: 3, to: normalized.pixels.count, by: 4).allSatisfy {
            normalized.pixels[$0] == 0xFF
        })
        #expect(decodedPNG == normalized)
    }

    @Test func invalidAndNonPNGDataAreRejected() {
        #expect(throws: SilkPNGCodecError.invalidImageData) {
            try codec.decode(Data())
        }
        #expect(throws: SilkPNGCodecError.unsupportedImageFormat) {
            try codec.decode(Data("not an image".utf8))
        }
    }

    @Test func encodingRejectsNonOpaquePixels() throws {
        let pixels = Data([0x10, 0x20, 0x30, 0x80])
        let buffer = try RGBA8PixelBuffer(width: 1, height: 1, pixels: pixels)

        #expect(throws: SilkPNGCodecError.requiresOpaquePixels) {
            try codec.encode(buffer)
        }
    }

    private func makePatternBuffer(
        width: Int,
        height: Int
    ) throws -> RGBA8PixelBuffer {
        var pixels = Data()
        pixels.reserveCapacity(width * height * 4)

        for index in 0 ..< width * height {
            pixels.append(UInt8(index % 251))
            pixels.append(UInt8((index * 3) % 251))
            pixels.append(UInt8((index * 7) % 251))
            pixels.append(0xFF)
        }

        return try RGBA8PixelBuffer(width: width, height: height, pixels: pixels)
    }

    private func makeJPEG(from buffer: RGBA8PixelBuffer) throws -> Data {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: buffer.pixels as CFData))
        let image = try #require(CGImage(
            width: buffer.width,
            height: buffer.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: buffer.width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGBitmapInfo.byteOrder32Big.rawValue
                    | CGImageAlphaInfo.premultipliedLast.rawValue
            ),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ))

        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
