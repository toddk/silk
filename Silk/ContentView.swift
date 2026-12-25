import PhotosUI
import SwiftUI
import UIKit

private enum AppFlow {
    case home
    case create
    case reveal
}

struct ContentView: View {
    @State private var flow = AppFlow.home
    @AppStorage("didFinishWalkthrough") private var didFinishWalkthrough = false
    @State private var replayWalkthrough = false

    var body: some View {
        switch flow {
        case .home:
            if !didFinishWalkthrough || replayWalkthrough {
                SilkWalkthrough {
                    didFinishWalkthrough = true
                    replayWalkthrough = false
                }
            } else {
                WorkflowHome(
                    createAction: { flow = .create },
                    revealAction: { flow = .reveal },
                    replayAction: { replayWalkthrough = true }
                )
            }
        case .create:
            CreateWorkflow(exitAction: { flow = .home })
        case .reveal:
            RevealWorkflow(exitAction: { flow = .home })
        }
    }
}

private struct WorkflowHome: View {
    @AppStorage(RevealDuration.key) private var duration = RevealDuration.standard
    let createAction: () -> Void
    let revealAction: () -> Void
    let replayAction: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                SilkEmblem(symbol: .photo)

                VStack(spacing: 8) {
                    Text("Silk")
                        .font(.largeTitle.bold())

                    Text("Protect a message inside a PNG, or reveal one you received.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 14) {
                    Button(action: createAction) {
                        Label("Create a Silk Image", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button(action: revealAction) {
                        Label("Reveal a Message", systemImage: "eye.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .frame(maxWidth: 480)

                Label(
                    "Messages are encrypted on this device.",
                    systemImage: "lock.shield"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)

                VStack(spacing: 12) {
                    LabeledContent("Clear revealed text after") {
                        Picker("Viewing time", selection: $duration) {
                            ForEach(RevealDuration.allCases, id: \.self) { option in
                                Text("\(option.rawValue) seconds").tag(option)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .frame(maxWidth: 360)

                    Button("How Silk Works", systemImage: "questionmark.circle", action: replayAction)
                }
            }
            .padding()
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        .background {
            LinearGradient(
                colors: [Color.accentColor.opacity(0.12), Color.clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
    }
}

private enum WizardStep: Int, CaseIterable, Identifiable {
    case photo
    case message
    case passphrase
    case protect
    case export

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .photo: "Photo"
        case .message: "Message"
        case .passphrase: "Passphrase"
        case .protect: "Protect"
        case .export: "Export"
        }
    }
}

private struct CreateWorkflow: View {
    let exitAction: () -> Void

    @State private var model = PhotoImportModel()
    @State private var step = WizardStep.photo
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var message = ""
    @State private var passphrase = ""
    @State private var passphraseConfirmation = ""
    @State private var wizardError: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 0) {
            WizardHeader(currentStep: step, exitAction: leaveWorkflow)

            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            WizardFooter(
                step: step,
                canContinue: canContinue,
                isWorking: model.isImporting || model.isEncoding,
                backAction: goBack,
                primaryAction: performPrimaryAction
            )
        }
        .padding()
        .background {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .modifier(WorkflowPrivacy(discard: leaveWorkflow))
        .task(id: selectedPhoto) {
            guard let selectedPhoto else {
                return
            }
            passphrase = ""
            passphraseConfirmation = ""
            message = ""
            wizardError = nil
            await model.importPhoto {
                try await selectedPhoto.loadTransferable(type: Data.self)
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .photo:
            PhotoStep(
                selectedPhoto: $selectedPhoto,
                importedPhoto: model.importedPhoto,
                isImporting: model.isImporting,
                errorMessage: model.errorMessage
            )
        case .message:
            MessageStep(
                message: $message,
                capacityByteCount: model.importedPhoto?.messageCapacityByteCount ?? 0
            )
        case .passphrase:
            PassphraseStep(
                passphrase: $passphrase,
                confirmation: $passphraseConfirmation,
                errorMessage: wizardError
            )
        case .protect:
            ProtectStep(
                importedPhoto: model.importedPhoto,
                messageByteCount: Data(message.utf8).count,
                isEncoding: model.isEncoding,
                errorMessage: model.senderErrorMessage
            )
        case .export:
            ExportStep(
                encodedPhoto: model.encodedPhoto,
                startOverAction: startOver
            )
        }
    }

    private var canContinue: Bool {
        switch step {
        case .photo:
            return model.importedPhoto != nil && !model.isImporting
        case .message:
            let byteCount = Data(message.utf8).count
            return byteCount > 0
                && byteCount <= (model.importedPhoto?.messageCapacityByteCount ?? 0)
        case .passphrase:
            return !passphrase.isEmpty && !passphraseConfirmation.isEmpty
        case .protect:
            return !model.isEncoding
        case .export:
            return false
        }
    }

    private func goBack() {
        guard let previous = WizardStep(rawValue: step.rawValue - 1),
              !model.isEncoding else {
            return
        }
        wizardError = nil
        if step == .passphrase {
            passphrase = ""
            passphraseConfirmation = ""
        }
        step = previous
    }

    private func performPrimaryAction() {
        switch step {
        case .photo:
            step = .message
        case .message:
            step = .passphrase
        case .passphrase:
            validatePassphraseAndContinue()
        case .protect:
            protectImage()
        case .export:
            break
        }
    }

    private func validatePassphraseAndContinue() {
        do {
            let policy = PassphrasePolicy()
            let first = try policy.validate(passphrase)
            let second = try policy.validate(passphraseConfirmation)
            guard first == second else {
                wizardError = "The passphrases don’t match."
                return
            }
            wizardError = nil
            step = .protect
        } catch PassphrasePolicyError.tooShort {
            wizardError = "Use a passphrase with at least 16 characters."
        } catch PassphrasePolicyError.tooLong {
            wizardError = "Use a passphrase with no more than 128 characters."
        } catch PassphrasePolicyError.surroundingWhitespace {
            wizardError = "Remove spaces from the beginning or end of the passphrase."
        } catch {
            wizardError = "Check the passphrase and try again."
        }
    }

    private func protectImage() {
        Task {
            guard step == .protect, !model.isEncoding else { return }
            let succeeded = await model.encodeMessage(
                message,
                passphrase: passphrase,
                confirmation: passphraseConfirmation
            )
            if succeeded {
                message = ""
                passphrase = ""
                passphraseConfirmation = ""
                step = .export
            }
        }
    }

    private func startOver() {
        model.reset()
        selectedPhoto = nil
        message = ""
        passphrase = ""
        passphraseConfirmation = ""
        wizardError = nil
        step = .photo
    }

    private func leaveWorkflow() {
        startOver()
        exitAction()
    }
}

private struct WizardHeader: View {
    let currentStep: WizardStep
    let exitAction: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: exitAction) {
                    Image(systemName: "xmark")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close create workflow")

                Image(systemName: SilkEmblem.Symbol.photo.rawValue)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text("Silk")
                    .font(.title2.bold())

                Spacer()

                Text("Step \(currentStep.rawValue + 1) of \(WizardStep.allCases.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(WizardStep.allCases) { step in
                    Capsule()
                        .fill(
                            step.rawValue <= currentStep.rawValue
                                ? AnyShapeStyle(Color.accentColor)
                                : AnyShapeStyle(.quaternary)
                        )
                        .frame(height: 5)
                        .accessibilityHidden(true)
                }
            }

            Text(currentStep.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.bottom, 16)
    }
}

private struct PhotoStep: View {
    @Binding var selectedPhoto: PhotosPickerItem?

    let importedPhoto: ImportedPhoto?
    let isImporting: Bool
    let errorMessage: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(
                title: "Choose the Envelope",
                detail: "Silk makes a lossless working copy. Your original photo is never modified."
            )

            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(.quaternary)

                if let importedPhoto,
                   let image = UIImage(data: importedPhoto.pngData) {
                    VStack(spacing: 8) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .accessibilityLabel("Selected photo")

                        Text(
                            "\(importedPhoto.width) × \(importedPhoto.height) · \(importedPhoto.messageCapacityByteCount.formatted(.byteCount(style: .file))) available"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 52))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("No photo selected")
                }

                if isImporting {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(.background.opacity(0.86))
                    ProgressView("Preparing PNG…")
                }
            }
            .frame(maxHeight: 280)
            .clipShape(RoundedRectangle(cornerRadius: 24))

            PhotosPicker(
                selection: $selectedPhoto,
                matching: .images,
                preferredItemEncoding: .current
            ) {
                Label(
                    importedPhoto == nil ? "Choose Photo" : "Choose Another Photo",
                    systemImage: "photo.on.rectangle"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isImporting)

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
        }
    }
}

private struct MessageStep: View {
    @Binding var message: String
    let capacityByteCount: Int

    private var messageByteCount: Int {
        Data(message.utf8).count
    }

    private var isOverCapacity: Bool {
        messageByteCount > capacityByteCount
    }

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(
                title: "Write the Message",
                detail: "The text is encrypted before it is hidden in the image."
            )

            ZStack(alignment: .topLeading) {
                if message.isEmpty {
                    Text("Write a message…")
                        .foregroundStyle(.tertiary)
                        .padding(12)
                        .accessibilityHidden(true)
                }

                TextEditor(text: $message)
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .writingToolsBehavior(.disabled)
                    .privacySensitive()
                    .padding(4)
            }
            .frame(maxHeight: 220)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))

            HStack {
                Text("\(messageByteCount.formatted()) bytes")
                Spacer()
                Text("\(capacityByteCount.formatted()) available")
            }
            .font(.caption)
            .foregroundStyle(isOverCapacity ? .red : .secondary)

            if isOverCapacity {
                ErrorBanner(message: "Shorten the message or choose a larger photo.")
            }

            Spacer(minLength: 0)
        }
    }
}

private struct PassphraseStep: View {
    @Binding var passphrase: String
    @Binding var confirmation: String

    let errorMessage: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(
                title: "Set the Shared Passphrase",
                detail: "The recipient needs this exact passphrase. Share it through a separate trusted channel."
            )

            VStack(spacing: 12) {
                SecureField("Shared passphrase", text: $passphrase)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)

                SecureField("Confirm passphrase", text: $confirmation)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)
            }
            .controlSize(.large)

            Label(
                "Use at least 16 characters. Five or more random words are recommended.",
                systemImage: "key.horizontal"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

            Label(
                "Silk cannot recover a forgotten passphrase.",
                systemImage: "exclamationmark.triangle"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            Spacer(minLength: 0)
        }
    }
}

private struct ProtectStep: View {
    let importedPhoto: ImportedPhoto?
    let messageByteCount: Int
    let isEncoding: Bool
    let errorMessage: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(
                title: "Protect the Image",
                detail: "Review the details, then encrypt and embed the message."
            )

            if let importedPhoto,
               let image = UIImage(data: importedPhoto.pngData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("Photo to protect")
            }

            VStack(spacing: 10) {
                ReviewRow(label: "Message", value: "\(messageByteCount.formatted()) bytes")
                ReviewRow(label: "Encryption", value: "AES-256-GCM")
                ReviewRow(label: "Key derivation", value: "PBKDF2 + HKDF")
                ReviewRow(label: "Embedding", value: "Seeded RGB LSB")
            }
            .padding()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))

            if isEncoding {
                ProgressView("Encrypting and embedding…")
            }

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            Spacer(minLength: 0)
        }
    }
}

private struct ExportStep: View {
    let encodedPhoto: EncodedPhoto?
    let startOverAction: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            StepTitle(
                title: "Protected Image Ready",
                detail: "Export the PNG without editing or recompressing it."
            )

            if let encodedPhoto,
               let image = UIImage(data: encodedPhoto.pngData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("Protected Silk image")

                ShareLink(
                    item: SilkPNGTransfer(pngData: encodedPhoto.pngData),
                    preview: SharePreview(
                        "Silk Image",
                        image: Image(uiImage: image)
                    )
                ) {
                    Label("Export PNG", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            Button("Create Another", action: startOverAction)
                .buttonStyle(.bordered)

            Spacer(minLength: 0)
        }
    }
}

private struct StepTitle: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

private struct ReviewRow: View {
    let label: LocalizedStringResource
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

private struct WizardFooter: View {
    let step: WizardStep
    let canContinue: Bool
    let isWorking: Bool
    let backAction: () -> Void
    let primaryAction: () -> Void

    var body: some View {
        if step != .export {
            HStack(spacing: 12) {
                if step != .photo {
                    Button("Back", action: backAction)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(isWorking)
                }

                Button(action: primaryAction) {
                    if isWorking && step == .protect {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label(primaryTitle, systemImage: primarySystemImage)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canContinue || isWorking)
            }
            .padding(.top, 12)
        }
    }

    private var primaryTitle: LocalizedStringResource {
        switch step {
        case .protect: "Encrypt and Embed"
        default: "Continue"
        }
    }

    private var primarySystemImage: String {
        switch step {
        case .protect: "lock.shield"
        default: "arrow.right"
        }
    }
}

private struct ErrorBanner: View {
    let message: LocalizedStringResource

    var body: some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    ContentView()
}
