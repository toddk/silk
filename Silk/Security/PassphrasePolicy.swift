import Foundation

enum PassphrasePolicyError: Error, Equatable {
    case tooShort(minimum: Int)
    case tooLong(maximum: Int)
    case surroundingWhitespace
}

nonisolated struct ValidatedPassphrase: Equatable, Sendable {
    let normalizedValue: String

    var utf8Data: Data {
        Data(normalizedValue.utf8)
    }
}

nonisolated struct PassphrasePolicy: Sendable {
    static let minimumCharacterCount = 16
    static let maximumCharacterCount = 128

    func validate(_ passphrase: String) throws -> ValidatedPassphrase {
        let normalized = passphrase.precomposedStringWithCanonicalMapping

        guard normalized.first?.isWhitespace != true,
              normalized.last?.isWhitespace != true else {
            throw PassphrasePolicyError.surroundingWhitespace
        }

        let characterCount = normalized.count
        guard characterCount >= Self.minimumCharacterCount else {
            throw PassphrasePolicyError.tooShort(minimum: Self.minimumCharacterCount)
        }
        guard characterCount <= Self.maximumCharacterCount else {
            throw PassphrasePolicyError.tooLong(maximum: Self.maximumCharacterCount)
        }

        return ValidatedPassphrase(normalizedValue: normalized)
    }
}
