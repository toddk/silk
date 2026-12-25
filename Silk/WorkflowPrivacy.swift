import LocalAuthentication
import SwiftUI

@MainActor
@Observable
final class WorkflowLock {
    private(set) var isLocked = false
    private(set) var errorMessage: LocalizedStringResource?
    private var attempt: LAContext?
    var isAuthenticating: Bool { attempt != nil }

    enum Visibility {
        case visible, interrupted, protected
    }

    func visibility(phase: ScenePhase, captured: Bool) -> Visibility {
        if isLocked || captured || phase == .background { return .protected }
        return phase == .active ? .visible : .interrupted
    }

    func lock() {
        isLocked = true
        attempt?.invalidate()
        attempt = nil
        errorMessage = nil
    }

    func unlock(using authenticate: (LAContext) async throws -> Bool) async {
        guard isLocked, attempt == nil else { return }
        let context = LAContext()
        attempt = context
        errorMessage = nil
        defer {
            if attempt === context { attempt = nil }
        }
        do {
            let success = try await authenticate(context)
            // A second background transition invalidates the old challenge.
            guard attempt === context, !Task.isCancelled else { return }
            if success {
                isLocked = false
            } else {
                errorMessage = "Authentication failed. Try again or discard this session."
            }
        } catch {
            guard attempt === context else { return }
            switch (error as? LAError)?.code {
            case .passcodeNotSet:
                errorMessage = "Set a device passcode to unlock Silk or discard this session."
            default:
                errorMessage = "Silk stayed locked. Try again or discard this session."
            }
        }
    }
}

struct WorkflowPrivacy: ViewModifier {
    let discard: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.isSceneCaptured) private var captured
    @State private var session = WorkflowLock()

    func body(content: Content) -> some View {
        let visibility = session.visibility(phase: phase, captured: captured)
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if visibility == .protected {
                if phase == .active { privacyScreen }
            } else {
                // Preserve system picker presentation during brief interruptions.
                content
                    .opacity(visibility == .visible ? 1 : 0)
                    .allowsHitTesting(visibility == .visible)
                    .accessibilityHidden(visibility != .visible)
            }
        }
        .animation(nil, value: visibility)
        .onChange(of: phase, initial: true) {
            if phase == .background { session.lock() }
        }
        .onChange(of: captured) {
            if captured && session.isAuthenticating { session.lock() }
        }
    }

    private var privacyScreen: some View {
        ScrollView {
            VStack(spacing: 20) {
                SilkEmblem(symbol: .lock)
                if captured {
                    Text("Screen capture active").font(.title.bold())
                    Text("Stop screen recording or mirroring to return to Silk.")
                } else {
                    Text("Session locked").font(.title.bold())
                    if let error = session.errorMessage {
                        Text(error).foregroundStyle(.secondary)
                    }
                    Button("Unlock Session") {
                        Task {
                            await session.unlock { context in
                                try await context.evaluatePolicy(
                                    .deviceOwnerAuthentication,
                                    localizedReason: "Resume your private Silk session."
                                )
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(session.isAuthenticating)
                }
                Button("Discard Session", role: .destructive) {
                    session.lock()
                    discard()
                }
            }
            .controlSize(.large)
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }
}
