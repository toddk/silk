# Silk

## Overview

Silk is an iOS application inspired by Apple culture from the early 2000s and 2010s and by the cyber tool depicted in *Along Came a Spider*. An image acts as the messaging envelope: a sender embeds a message in an image, and an intended recipient extracts it.

The first milestone is a local proof of concept. It will demonstrate secure payload preparation, embedding into a lossless image, extraction, and deletion without requiring a Silk-operated backend.

See the [implementation plan](IMPLEMENTATION_PLAN.md) for progress, remaining work, acceptance tests, and decisions that need review.

## Product Principles

- Encoding and decoding must work without a network connection.
- The app should use Apple platform capabilities before introducing third-party dependencies.
- The media carrying the message should remain the focus of the interface.
- The experience should feel like a serious, polished cybersecurity utility with restrained moments of fun.
- Long-running or distracting animations should be avoided.
- New users should receive a concise walkthrough explaining what Silk does and what protections it does and does not provide.
- The app should identify the algorithms used to encrypt, embed, and extract a payload.

## Initial Scope

The proof of concept targets iOS 27, the latest major iOS version at the time this plan was revised.

The local proof of concept includes:

1. Importing a lossless PNG from the photo library or capturing an image and converting a copy to a supported lossless representation.
2. Creating an unstructured text message.
3. Protecting the payload with a passphrase-derived key and authenticated encryption.
4. Embedding the protected payload into the image using least-significant-bit (LSB) steganography.
5. Exporting a new image without modifying the source asset.
6. Importing a Silk image and extracting its payload locally.
7. Requiring the correct passphrase before plaintext can be recovered.
8. Keeping decoded plaintext in memory only for the minimum practical time.
9. Allowing the app-owned image and associated local records to be deleted.

Accounts, contact discovery, remote notifications, backend delivery, cross-device history, video, and lossy-image steganography are outside the first proof-of-concept milestone.

## Threat Model

The proof of concept is intended to mitigate:

- Casual discovery that an image contains a hidden message.
- Recovery of intercepted message contents without the passphrase.
- Recovery by people who are not selected recipients.
- Undetected modification or corruption of the encrypted payload.

The proof of concept does not claim to protect against:

- A compromised or unlocked endpoint.
- A weak, reused, observed, or voluntarily shared passphrase.
- Traffic analysis or forensic steganalysis by a sophisticated adversary.
- Destructive image transformations such as resizing, recompression, cropping, or format conversion.
- Copies already exported to other apps, devices, backups, or recipients.

Steganography hides the presence of a payload; it is not a substitute for encryption. Payload confidentiality and integrity must be provided independently of the embedding algorithm.

## Passphrase Model

Silk asks for the shared passphrase separately for each Create or Reveal operation. It does not save the passphrase or provide account recovery.

For the MVP, a sender and recipient must have established the same passphrase through a separate trusted channel. Everyone who knows that passphrase has equivalent access. The MVP therefore protects a shared conversation or group rather than providing cryptographically independent access for each named recipient. Per-recipient keys and envelopes are deferred.

A long-lived shared passphrase has important limitations:

- Silk cannot distinguish among people who know it.
- Any participant can attempt to decode any intercepted image protected by it.
- Removing a participant requires establishing a new passphrase and re-encoding future messages.
- Silk cannot revoke access to an image someone already possesses.
- A forgotten passphrase cannot be recovered.
- Passphrase protection does not by itself prove who authored a message.

The MVP requires a long, unique passphrase:

- At least 16 user-perceived characters after Unicode normalization.
- Up to 128 user-perceived characters.
- Internal spaces are allowed so several random words can be used.
- Five or more randomly selected words are recommended.
- Leading or trailing whitespace is rejected rather than silently removed.
- The passphrase is case-sensitive.
- Create requires entering the passphrase twice and allows pasting from a password manager.

Before conversion to UTF-8, Silk must normalize the passphrase to Unicode Normalization Form C (NFC). The same normalization and validation rules apply during encoding and decoding. These rules must be covered by compatibility test vectors.

The setup and onboarding experience must explain the shared-passphrase limitations and the value of using random words rather than a quotation or familiar sentence. The passphrase must not be stored as plaintext, logged, embedded in an image, or included in analytics.

## Encryption, Integrity, and Embedding Seed

The MVP uses the following algorithm suite:

- PBKDF2-HMAC-SHA-256 transforms the normalized UTF-8 passphrase and a unique 16-byte random salt into master key material.
- The PBKDF2 work factor is stored in the header, calibrated on supported devices to take approximately 250–500 milliseconds, and validated against documented minimum and maximum bounds before derivation.
- HKDF-SHA-256 derives cryptographically separate values from the master key using the context labels `Silk encryption v1` and `Silk embedding v1`.
- AES-256-GCM encrypts and authenticates the UTF-8 message using a unique random 12-byte nonce and a 16-byte authentication tag.
- The embedding-derived value determines the pseudorandom order of eligible pixel channels for LSB embedding and extraction.

Using a passphrase only to choose embedding locations would obscure the message but would not encrypt it. Silk must encrypt before embedding. Encryption-key material must never be reused directly as the embedding seed.

The salt, nonce, work factor, ciphertext length, format marker, and version are not secret. They form a small bootstrap header stored in deterministic, unseeded pixel locations because the decoder needs them before it can derive the embedding seed. The header must be supplied to AES-GCM as authenticated additional data so modification is detected. The encrypted body and authentication tag then use the passphrase-derived traversal. The passphrase and derived keys are secret.

The implementation must use Apple platform cryptography where it provides the required primitive. No custom cryptographic primitive should be invented. Parameters must be documented before implementation and covered by known-answer, normalization, tamper, wrong-passphrase, and round-trip tests.

Authenticated encryption protects confidentiality and detects ciphertext or header modification and incorrect passphrases. Cryptographic author verification is deferred because it requires a durable signing identity and key-distribution design.

## Image Formats and Steganography

### Initial format

The first implementation will use LSB embedding in a lossless PNG representation. Silk will create and modify its own copy rather than altering the user's original asset.

Capacity must be calculated from the actual pixel representation and payload overhead before embedding. The UI must show the available payload capacity and reject an oversized message before modifying an image.

The encoder and decoder must use a versioned, deterministic channel layout and must validate bounds before reading or writing pixel data. Extraction failures must be explicit and must not return partial plaintext.

### HEIC and JPEG research

HEIC/HEIF can store either lossless or lossy image data, but ordinary export and sharing workflows may transcode or recompress it. LSB data is therefore not assumed to survive a HEIC workflow without a specifically controlled lossless pipeline and verification.

JPEG does not preserve pixel LSBs. JPEG-capable steganography generally modifies quantized transform coefficients and requires a different algorithm, capacity model, and resistance analysis. More robust approaches are available, but none should be added until the required transformations are defined and the implementation has received security and interoperability review.

Future format evaluation should test survival through:

- Photos import and export.
- AirDrop.
- The iOS share sheet and common messaging applications.
- Metadata stripping.
- Format conversion.
- Resizing and cropping.
- Lossy recompression at representative quality levels.

PNG LSB, HEIC, JPEG, and future video algorithms should conform to a common internal embedding interface so that format-specific implementations can evolve without changing payload protection.

## Payload Design

The MVP application payload is plain text encoded as UTF-8 bytes before encryption. It does not require a general-purpose JSON, property-list, or Protocol Buffers document.

Some binary framing is still required so extraction can determine what to read and reject malformed or incompatible data. The minimal container should include:

- A short format marker and container version.
- The encrypted payload length.
- The random salt and required nonce.
- Authenticated ciphertext and integrity tag.

Algorithm choices may be fixed by the container version for the MVP rather than repeated as verbose serialized fields. Any future algorithm change requires a new supported version.

Arbitrary binary payloads, author metadata, timestamps, recipient lists, and general extensible serialization are deferred. Unencrypted framing must be minimized because it can reveal that an image contains a Silk payload.

## Network and Sharing

Encoding and decoding remain local.

Silk should eventually support two receiving routes with different behavior:

1. **External sharing:** AirDrop, the share sheet, or another application transports the image. The recipient explicitly opens or imports the image into Silk. Silk does not promise its own arrival notification for this route.
2. **Silk-managed delivery:** A future Apple-native cloud design may support delivery and remote notifications. This route is deferred and must not be assumed by the proof of concept.

Transport must not be responsible for payload confidentiality or integrity.

## Accounts and Apple-Native Services

A Silk-operated backend is not desired at this time. Sign in with Apple is the preferred account experience if accounts become necessary.

The proof of concept does not require an account. Before adding one, the project should evaluate Apple-native strategies that minimize operational burden, including Sign in with Apple, iCloud/CloudKit private data, iCloud Keychain where appropriate, and platform sharing capabilities.

This evaluation must clarify:

- Whether an account is needed for authentication, display identity, contact discovery, key distribution, or delivery.
- Which features can work without a server component.
- What Apple-hosted state exists and how it is deleted.
- How cryptographic identity would persist or intentionally fail to persist across devices.
- The privacy consequences of contact discovery.

Sign in with Apple must not be treated as a replacement for encryption-key exchange or recipient verification.

## Future Contact Management

Contact management is deferred until identity and delivery are designed. Potential future behavior includes:

- Inviting a person by SMS using a universal link.
- Accepting or rejecting invitations in Silk.
- Associating a verified cryptographic identity with a contact.
- Selecting one or more recipients before embedding.

Silk must not upload a user's address book or expose contact relationships without an explicit privacy design and user consent.

## Sender Workflow

1. Open Silk and view locally stored sent or received images.
2. Start a new session.
3. Capture an image or import one from the photo library.
4. Silk creates an app-owned working copy in the supported format.
5. Enter a plain-text message and confirm the shared passphrase.
6. Review the calculated capacity and protection details.
7. Confirm encryption and embedding.
8. Preview and export the resulting image through an available sharing route.

Recipient selection through accounts or contacts is deferred. The proof of concept uses the shared passphrase model documented above.

## Receiver Workflow

1. Receive an image through an external sharing route.
2. Explicitly open or import it into Silk.
3. Let Silk inspect the image for a supported, versioned payload.
4. Supply the shared passphrase for this image.
5. After successful decryption, hold to read the message. Releasing hides the text. When viewing time expires, enter the passphrase again to read it.
6. Choose to keep the app-owned image, delete it, or create a sanitized copy that no longer contains a recoverable Silk payload.

Future Silk-managed delivery may add arrival notifications.

## Storage, Privacy, and Deletion

- Launch and Home require no device authentication. Silk covers Create and Reveal during interruptions and detected screen capture. After backgrounding, resume with Face ID, Touch ID or the device passcode, or discard the session. Drafts remain in memory behind the lock.
- Home offers a replayable introduction and a viewing interval of 15, 30, 60 (default) or 120 seconds. Silk remembers these two preferences. The timer starts at decryption and continues while hidden. Silk checks the deadline when it resumes after suspension.
- Revealed text does not support selection or copying. Silk cannot prevent screenshots or another camera from recording the display.
- Imported source assets must not be modified.
- Silk should create an app-owned copy for encoding and local history.
- Decoded plaintext must not be written to persistent storage, logs, analytics, notifications, or previews.
- The MVP message history is local only.
- Storage interfaces should avoid coupling history to a particular synchronization mechanism so an explicitly designed sync capability can be added later.
- Deleting a message must remove app-owned image copies, thumbnails, indexes, and associated application records.
- Deleting a payload while keeping the photo should create a sanitized replacement and remove the encoded app-owned original.
- Sensitive values must not be logged.

Deletion can remove data controlled by Silk, but the app cannot guarantee erasure of exported copies, recipient copies, system backups, filesystem snapshots, or data retained by other applications. The UI must communicate that boundary accurately. Merely distorting a few embedded bits is not sufficient unless validation confirms that no supported decoder can recover or partially recover the payload.

## Dependency and Supply-Chain Policy

Prefer Apple frameworks and a small in-project implementation. Do not use dependencies originating from, maintained from, or controlled by entities in China, Russia, or Israel.

Before adding any dependency:

1. Confirm the repository and Apple platforms do not already provide the capability.
2. Document the dependency's maintainers, ownership, source location, release process, license, and transitive dependencies.
3. Verify that its provenance complies with the geographic restriction.
4. Pin and review the exact version.
5. Record the reason it is necessary.

If provenance cannot be established confidently, the dependency must not be used. No dependency may be added solely to avoid a small amount of straightforward implementation.

## Design Direction

The interface should evoke early-2000s and 2010s Apple culture without copying protected artwork or compromising usability. It should remain performant, accessible, and focused on the selected image.

The onboarding walkthrough should explain:

- What steganography does.
- Why Silk also encrypts its payload.
- Which image transformations may destroy a message.
- That forgotten passphrases cannot be recovered.
- That deletion cannot retract exported copies.

## Testing Requirements

Behavioral changes require automated tests. The proof of concept should cover at least:

- Encryption and decryption round trips.
- LSB embedding and extraction round trips.
- Deterministic embedding and extraction with the same passphrase.
- Failure to extract with a different passphrase.
- Correct and incorrect passphrases for authenticated decryption.
- Tampered authentication tags, ciphertext, headers, and pixel data.
- Truncated and malformed images.
- Payload capacity boundaries and oversized-message rejection.
- Unsupported payload and algorithm versions.
- Confirmation that plaintext is not included in persisted models.
- Sanitization followed by failed extraction.
- Source images remaining unchanged.

Manual testing should verify Photos import/export, AirDrop, share-sheet behavior, memory pressure, accessibility, and representative device performance.

## Future Decisions

The following decisions are intentionally deferred:

- Supported device families.
- The calibrated PBKDF2 minimum, default, and maximum work-factor bounds for supported hardware.
- Durable author identity and signature verification.
- CloudKit or other Apple-hosted delivery and notification architecture.
- Contact discovery and invitation privacy.
- Cross-device history synchronization.
- HEIC/HEIF, JPEG, video, and robust steganography support.
- Arbitrary binary payload limits.
