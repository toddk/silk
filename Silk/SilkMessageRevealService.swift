import Foundation

nonisolated struct SilkMessageRevealService: Sendable {
    private let crypto: SilkCryptoService

    init(crypto: SilkCryptoService = SilkCryptoService()) {
        self.crypto = crypto
    }

    func revealMessage(in pngData: Data, passphrase: String) throws -> String {
        let buffer = try SilkPNGCodec().decode(pngData)
        let embedding = SilkLSBEmbeddingService()
        let header = try embedding.extractBootstrap(
            byteCount: SilkCryptoService.bootstrapHeaderByteCount,
            from: buffer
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
            from: buffer
        )
        return try crypto.open(
            header + body,
            passphrase: passphrase
        ).plaintext
    }
}
