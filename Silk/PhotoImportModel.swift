import Foundation
import Observation
import PhotosUI
import SwiftUI

nonisolated struct ImportedPhoto: Equatable, Sendable {
    let pngData: Data
    let width: Int
    let height: Int
    let messageCapacityByteCount: Int
}

nonisolated struct EncodedPhoto: Equatable, Sendable {
    let pngData: Data
}

enum PhotoImportError: Error {
    case noTransferableData
}

enum SenderWorkflowError: Error {
    case noImportedPhoto
    case emptyMessage
    case passphrasesDoNotMatch
    case messageTooLarge
}

@MainActor
@Observable
final class PhotoImportModel {
    private(set) var importedPhoto: ImportedPhoto?
    private(set) var encodedPhoto: EncodedPhoto?
    private(set) var isImporting = false
    private(set) var isEncoding = false
    private(set) var errorMessage: LocalizedStringResource?
    private(set) var senderErrorMessage: LocalizedStringResource?

    private var activeImportID: UUID?
    private var activeEncodingID: UUID?

    func reset() {
        activeImportID = nil
        activeEncodingID = nil
        importedPhoto = nil
        encodedPhoto = nil
        isImporting = false
        isEncoding = false
        errorMessage = nil
        senderErrorMessage = nil
    }

    func importPhoto(from item: PhotosPickerItem) async {
        let importID = UUID()
        activeImportID = importID
        isImporting = true
        errorMessage = nil
        senderErrorMessage = nil
        encodedPhoto = nil

        defer {
            if activeImportID == importID {
                isImporting = false
            }
        }

        do {
            guard let sourceData = try await item.loadTransferable(type: Data.self) else {
                throw PhotoImportError.noTransferableData
            }
            try Task.checkCancellation()

            let importedPhoto = try await Task.detached(priority: .userInitiated) {
                let codec = SilkPNGCodec()
                let buffer = try codec.normalizeImage(sourceData)
                let pngData = try codec.encode(buffer)
                let capacity = SilkLSBEmbeddingService().capacity(of: buffer)
                let messageCapacity = max(
                    0,
                    capacity.payloadByteCount
                        - SilkCryptoService.containerOverheadByteCount
                )

                return ImportedPhoto(
                    pngData: pngData,
                    width: buffer.width,
                    height: buffer.height,
                    messageCapacityByteCount: messageCapacity
                )
            }.value

            try Task.checkCancellation()
            guard activeImportID == importID else {
                return
            }
            self.importedPhoto = importedPhoto
        } catch is CancellationError {
            return
        } catch {
            guard activeImportID == importID else {
                return
            }
            importedPhoto = nil
            errorMessage = message(for: error)
        }
    }

    func encodeMessage(
        _ message: String,
        passphrase: String,
        confirmation: String
    ) async -> Bool {
        guard let importedPhoto else {
            senderErrorMessage = senderMessage(for: SenderWorkflowError.noImportedPhoto)
            return false
        }

        let messageByteCount = Data(message.utf8).count
        guard messageByteCount > 0 else {
            senderErrorMessage = senderMessage(for: SenderWorkflowError.emptyMessage)
            return false
        }
        let validatedPassphrase: ValidatedPassphrase
        do {
            let policy = PassphrasePolicy()
            validatedPassphrase = try policy.validate(passphrase)
            let validatedConfirmation = try policy.validate(confirmation)
            guard validatedPassphrase == validatedConfirmation else {
                senderErrorMessage = senderMessage(
                    for: SenderWorkflowError.passphrasesDoNotMatch
                )
                return false
            }
        } catch {
            senderErrorMessage = senderMessage(for: error)
            return false
        }
        guard messageByteCount <= importedPhoto.messageCapacityByteCount else {
            senderErrorMessage = senderMessage(for: SenderWorkflowError.messageTooLarge)
            return false
        }

        let encodingID = UUID()
        activeEncodingID = encodingID
        isEncoding = true
        senderErrorMessage = nil
        encodedPhoto = nil

        defer {
            if activeEncodingID == encodingID {
                isEncoding = false
            }
        }

        do {
            let encodedPhoto = try await Task.detached(priority: .userInitiated) {
                let codec = SilkPNGCodec()
                let sourceBuffer = try codec.decode(importedPhoto.pngData)
                let sealedMessage = try SilkCryptoService().seal(
                    message,
                    passphrase: validatedPassphrase.normalizedValue
                )
                let embeddedBuffer = try SilkLSBEmbeddingService().embed(
                    sealedMessage.container,
                    bootstrapByteCount: SilkCryptoService.bootstrapHeaderByteCount,
                    seed: sealedMessage.embeddingSeed,
                    in: sourceBuffer
                )
                return EncodedPhoto(pngData: try codec.encode(embeddedBuffer))
            }.value

            try Task.checkCancellation()
            guard activeEncodingID == encodingID else {
                return false
            }
            self.encodedPhoto = encodedPhoto
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard activeEncodingID == encodingID else {
                return false
            }
            senderErrorMessage = senderMessage(for: error)
            return false
        }
    }

    private func senderMessage(for error: Error) -> LocalizedStringResource {
        switch error {
        case SenderWorkflowError.noImportedPhoto:
            "Choose a photo before creating a Silk image."
        case SenderWorkflowError.emptyMessage:
            "Enter a message to protect."
        case SenderWorkflowError.passphrasesDoNotMatch:
            "The passphrases don’t match."
        case SenderWorkflowError.messageTooLarge,
             SilkCryptoError.messageTooLarge,
             SilkEmbeddingError.insufficientCapacity:
            "This message is too large for the selected photo."
        case PassphrasePolicyError.tooShort:
            "Use a passphrase with at least 16 characters."
        case PassphrasePolicyError.tooLong:
            "Use a passphrase with no more than 128 characters."
        case PassphrasePolicyError.surroundingWhitespace:
            "Remove spaces from the beginning or end of the passphrase."
        default:
            "Silk couldn’t create the protected image. Please try again."
        }
    }

    private func message(for error: Error) -> LocalizedStringResource {
        switch error {
        case SilkPNGCodecError.imageTooLarge:
            "This image is too large for Silk’s 40-megapixel limit."
        case SilkPNGCodecError.invalidImageData,
             SilkPNGCodecError.unsupportedImageFormat,
             PhotoImportError.noTransferableData:
            "Silk couldn’t read that image. Choose another photo."
        default:
            "Silk couldn’t prepare this photo. Please try again."
        }
    }
}
