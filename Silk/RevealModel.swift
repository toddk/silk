import Foundation
import Observation
import SwiftUI

enum RevealDuration: Int, CaseIterable {
    case brief = 15
    case short = 30
    case standard = 60
    case extended = 120

    static let key = "revealDurationSeconds"
}

nonisolated struct RevealPhoto: Equatable, Sendable {
    let pngData: Data
    let width: Int
    let height: Int

    init(pngData: Data) throws {
        let buffer = try SilkPNGCodec().decode(pngData)
        let embedding = SilkLSBEmbeddingService()
        let header = try embedding.extractBootstrap(
            byteCount: SilkCryptoService.bootstrapHeaderByteCount,
            from: buffer
        )
        let requiredBytes = try SilkCryptoService().declaredContainerByteCount(from: header)
        guard requiredBytes <= embedding.capacity(of: buffer).payloadByteCount else {
            throw SilkCryptoError.messageTooLarge
        }

        self.pngData = pngData
        width = buffer.width
        height = buffer.height
    }
}

enum RevealWorkflowError: Error {
    case noTransferableData
    case noImportedPhoto
}

@MainActor
@Observable
final class RevealModel {
    private(set) var importedPhoto: RevealPhoto?
    private(set) var revealedMessage: String?
    private(set) var expiration: ContinuousClock.Instant?
    private(set) var isImporting = false
    private(set) var isRevealing = false
    private(set) var importErrorMessage: LocalizedStringResource?
    private(set) var revealErrorMessage: LocalizedStringResource?

    private var activeImportID: UUID?
    private var activeRevealID: UUID?

    func reset() {
        activeImportID = nil
        importedPhoto = nil
        clearRevealedMessage()
        isImporting = false
        importErrorMessage = nil
    }

    func clearRevealedMessage() {
        activeRevealID = nil
        isRevealing = false
        revealedMessage = nil
        expiration = nil
        revealErrorMessage = nil
    }

    func visibleMessage(holding: Bool, now: ContinuousClock.Instant = .now) -> String? {
        guard holding, let expiration, now < expiration else { return nil }
        return revealedMessage
    }

    func expireIfNeeded(now: ContinuousClock.Instant = .now) {
        guard let expiration, now >= expiration else { return }
        clearRevealedMessage()
        revealErrorMessage = "Viewing time ended. Enter the shared passphrase to view the message again."
    }

    func importPhoto(loadData: () async throws -> Data?) async {
        reset()
        let importID = UUID()
        activeImportID = importID
        isImporting = true

        defer {
            if activeImportID == importID {
                isImporting = false
            }
        }

        do {
            guard let sourceData = try await loadData() else {
                throw RevealWorkflowError.noTransferableData
            }
            try Task.checkCancellation()

            let photo = try await Task.detached(priority: .userInitiated) {
                try RevealPhoto(pngData: sourceData)
            }.value

            try Task.checkCancellation()
            guard activeImportID == importID else {
                return
            }
            importedPhoto = photo
        } catch is CancellationError {
            return
        } catch {
            guard activeImportID == importID else {
                return
            }
            importErrorMessage = importMessage(for: error)
        }
    }

    func reveal(passphrase: String, duration: RevealDuration = .standard) async -> Bool {
        clearRevealedMessage()
        guard let importedPhoto else {
            revealErrorMessage = revealMessage(for: RevealWorkflowError.noImportedPhoto)
            return false
        }

        let validatedPassphrase: ValidatedPassphrase
        do {
            validatedPassphrase = try PassphrasePolicy().validate(passphrase)
        } catch {
            revealErrorMessage = revealMessage(for: error)
            return false
        }

        let revealID = UUID()
        activeRevealID = revealID
        isRevealing = true

        defer {
            if activeRevealID == revealID {
                isRevealing = false
            }
        }

        do {
            let plaintext = try await Task.detached(priority: .userInitiated) {
                try SilkMessageRevealService().revealMessage(
                    in: importedPhoto.pngData,
                    passphrase: validatedPassphrase.normalizedValue
                )
            }.value

            try Task.checkCancellation()
            guard activeRevealID == revealID else {
                return false
            }
            expiration = .now.advanced(by: .seconds(duration.rawValue))
            revealedMessage = plaintext
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard activeRevealID == revealID else {
                return false
            }
            revealErrorMessage = revealMessage(for: error)
            return false
        }
    }

    private func importMessage(for error: Error) -> LocalizedStringResource {
        switch error {
        case SilkPNGCodecError.imageTooLarge:
            "This image is too large for Silk’s 40-megapixel limit."
        case SilkPNGCodecError.invalidImageData,
             SilkPNGCodecError.unsupportedImageFormat,
             RevealWorkflowError.noTransferableData:
            "Choose the original Silk PNG. Edited or converted images cannot be opened."
        case SilkEmbeddingError.insufficientCapacity:
            "This image is too small to contain a Silk message."
        case SilkCryptoError.invalidContainer,
             SilkCryptoError.unsupportedVersion,
             SilkCryptoError.unsupportedKeyDerivation,
             SilkCryptoError.invalidIterationCount,
             SilkCryptoError.messageTooLarge:
            revealMessage(for: error)
        default:
            "Silk couldn’t read that image. Choose the original PNG."
        }
    }

    private func revealMessage(for error: Error) -> LocalizedStringResource {
        switch error {
        case RevealWorkflowError.noImportedPhoto:
            "Choose a Silk image first."
        case PassphrasePolicyError.tooShort:
            "Use the shared passphrase of at least 16 characters."
        case PassphrasePolicyError.tooLong:
            "The passphrase must contain no more than 128 characters."
        case PassphrasePolicyError.surroundingWhitespace:
            "Remove spaces from the beginning or end of the passphrase."
        case SilkCryptoError.authenticationFailed:
            "The passphrase is incorrect, or the image was changed."
        case SilkCryptoError.invalidContainer,
             SilkCryptoError.unsupportedVersion,
             SilkCryptoError.unsupportedKeyDerivation,
             SilkCryptoError.invalidIterationCount:
            "This is not a supported Silk image."
        case SilkCryptoError.messageTooLarge,
             SilkEmbeddingError.insufficientCapacity:
            "The Silk image is damaged or incomplete."
        default:
            "Silk couldn’t reveal this message. Check the image and passphrase."
        }
    }
}
