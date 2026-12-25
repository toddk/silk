import PhotosUI
import SwiftUI
import UIKit

private enum RevealStep: Int, CaseIterable, Identifiable {
    case image
    case passphrase
    case message

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .image: "Image"
        case .passphrase: "Passphrase"
        case .message: "Message"
        }
    }
}

struct RevealWorkflow: View {
    let exitAction: () -> Void

    @State private var model = RevealModel()
    @State private var step = RevealStep.image
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var passphrase = ""
    @AppStorage(RevealDuration.key) private var duration = RevealDuration.standard
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            RevealHeader(currentStep: step, exitAction: leaveWorkflow)

            revealContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            RevealFooter(
                step: step,
                canContinue: canContinue,
                isWorking: model.isImporting || model.isRevealing,
                backAction: goBack,
                primaryAction: performPrimaryAction
            )
        }
        .padding()
        .background {
            LinearGradient(
                colors: [Color.accentColor.opacity(0.08), Color.clear],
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
            step = .image
            await model.importPhoto {
                try await selectedPhoto.loadTransferable(type: Data.self)
            }
        }
        .task(id: model.expiration) {
            guard let deadline = model.expiration else { return }
            do {
                try await ContinuousClock().sleep(until: deadline)
            } catch {
                // SwiftUI cancels the timer on reset, replacement or exit.
                return
            }
            expireMessage()
        }
        .onChange(of: phase) {
            if phase == .active { expireMessage() }
        }
    }

    private func expireMessage() {
        model.expireIfNeeded()
        if step == .message && model.expiration == nil {
            step = .passphrase
        }
    }

    @ViewBuilder
    private var revealContent: some View {
        switch step {
        case .image:
            RevealImageStep(
                selectedPhoto: $selectedPhoto,
                importedPhoto: model.importedPhoto,
                isImporting: model.isImporting,
                errorMessage: model.importErrorMessage
            )
        case .passphrase:
            RevealPassphraseStep(
                passphrase: $passphrase,
                isRevealing: model.isRevealing,
                errorMessage: model.revealErrorMessage
            )
        case .message:
            if let deadline = model.expiration {
                RevealedMessageStep(model: model, deadline: deadline, startOverAction: startOver)
            }
        }
    }

    private var canContinue: Bool {
        switch step {
        case .image:
            model.importedPhoto != nil && !model.isImporting
        case .passphrase:
            !passphrase.isEmpty && !model.isRevealing
        case .message:
            false
        }
    }

    private func goBack() {
        guard !model.isRevealing else {
            return
        }
        switch step {
        case .image:
            leaveWorkflow()
        case .passphrase:
            passphrase = ""
            step = .image
        case .message:
            model.clearRevealedMessage()
            passphrase = ""
            step = .passphrase
        }
    }

    private func performPrimaryAction() {
        switch step {
        case .image:
            step = .passphrase
        case .passphrase:
            Task {
                guard step == .passphrase, !model.isRevealing else { return }
                let input = passphrase
                passphrase = ""
                if await model.reveal(passphrase: input, duration: duration) {
                    step = .message
                }
            }
        case .message:
            break
        }
    }

    private func startOver() {
        model.reset()
        selectedPhoto = nil
        passphrase = ""
        step = .image
    }

    private func leaveWorkflow() {
        startOver()
        exitAction()
    }
}

private struct RevealHeader: View {
    let currentStep: RevealStep
    let exitAction: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: exitAction) {
                    Image(systemName: "xmark")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close reveal workflow")

                Image(systemName: "eye.fill")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text("Reveal")
                    .font(.title2.bold())

                Spacer()

                Text("Step \(currentStep.rawValue + 1) of \(RevealStep.allCases.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(RevealStep.allCases) { step in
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

private struct RevealImageStep: View {
    @Binding var selectedPhoto: PhotosPickerItem?

    let importedPhoto: RevealPhoto?
    let isImporting: Bool
    let errorMessage: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 16) {
            RevealStepTitle(
                title: "Choose a Silk Image",
                detail: "Select the original exported PNG. Editing or converting it can remove the hidden message."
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
                            .accessibilityLabel("Selected Silk image")

                        Text("\(importedPhoto.width) × \(importedPhoto.height) · PNG")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    Image(systemName: SilkEmblem.Symbol.photo.rawValue)
                        .font(.system(size: 52))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("No Silk image selected")
                }

                if isImporting {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(.background.opacity(0.86))
                    ProgressView("Reading PNG…")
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
                    importedPhoto == nil ? "Choose Silk Image" : "Choose Another Image",
                    systemImage: "photo.on.rectangle"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isImporting)

            if let errorMessage {
                RevealErrorBanner(message: errorMessage)
            }
        }
    }
}

private struct RevealPassphraseStep: View {
    @Binding var passphrase: String

    let isRevealing: Bool
    let errorMessage: LocalizedStringResource?

    var body: some View {
        VStack(spacing: 16) {
            RevealStepTitle(
                title: "Enter the Shared Passphrase",
                detail: "Use the exact passphrase the sender shared through a separate trusted channel."
            )

            SecureField("Shared passphrase", text: $passphrase)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .privacySensitive()
                .disabled(isRevealing)

            Label(
                "Silk verifies the passphrase and image before showing any text.",
                systemImage: "lock.shield"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if isRevealing {
                ProgressView("Decrypting message…")
            }

            if let errorMessage {
                RevealErrorBanner(message: errorMessage)
            }

            Spacer(minLength: 0)
        }
    }
}

private struct RevealedMessageStep: View {
    let model: RevealModel
    let deadline: ContinuousClock.Instant
    let startOverAction: () -> Void
    @GestureState private var holding = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.isSceneCaptured) private var captured

    var body: some View {
        VStack(spacing: 16) {
            RevealStepTitle(
                title: "Message Ready",
                detail: "Hold the button to read. Release to hide. When time runs out, enter the passphrase again."
            )

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let remaining = ContinuousClock.now.duration(to: deadline).components
                let seconds = max(0, remaining.seconds + (remaining.attoseconds > 0 ? 1 : 0))
                Label("Clears in \(seconds)s", systemImage: "timer")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            ZStack {
                if let message = model.visibleMessage(holding: holding && phase == .active && !captured) {
                    ScrollView {
                        Text(verbatim: message)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.disabled)
                            .padding()
                    }
                } else {
                    Label("Message hidden", systemImage: "eye.slash")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .privacySensitive()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))

            Label("Hold to View", systemImage: "hand.tap.fill")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(.blue.gradient, in: Capsule())
                .contentShape(Capsule())
                .gesture(DragGesture(minimumDistance: 0).updating($holding) { _, pressed, _ in
                    pressed = true
                })
                .accessibilityAddTraits([.isButton, .allowsDirectInteraction])
                .accessibilityHint("Touch and hold to show the message. Release to hide it.")

            Button("Reveal Another", action: startOverAction)
                .buttonStyle(.bordered)
        }
    }
}

private struct RevealFooter: View {
    let step: RevealStep
    let canContinue: Bool
    let isWorking: Bool
    let backAction: () -> Void
    let primaryAction: () -> Void

    var body: some View {
        if step != .message {
            HStack(spacing: 12) {
                Button(step == .image ? "Home" : "Back", action: backAction)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isWorking)

                Button(action: primaryAction) {
                    Text(step == .passphrase ? "Reveal Message" : "Continue")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canContinue || isWorking)
            }
            .padding(.top, 16)
        }
    }
}

private struct RevealStepTitle: View {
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

private struct RevealErrorBanner: View {
    let message: LocalizedStringResource

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}
