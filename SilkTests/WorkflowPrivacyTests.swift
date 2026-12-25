import Foundation
import LocalAuthentication
import SwiftUI
import Testing
import UIKit
@testable import Silk

@MainActor
struct WorkflowPrivacyTests {
    @Test func walkthroughAndLockSymbolsAreAvailable() {
        for symbol in SilkEmblem.Symbol.allCases {
            #expect(UIImage(systemName: symbol.rawValue) != nil)
        }
    }

    @Test func temporaryInterruptionsAndScreenCaptureConcealTheWorkflow() {
        let session = WorkflowLock()
        #expect(session.visibility(phase: .active, captured: false) == .visible)
        #expect(session.visibility(phase: .inactive, captured: false) == .interrupted)
        #expect(session.visibility(phase: .background, captured: false) == .protected)
        #expect(session.visibility(phase: .active, captured: true) == .protected)
        #expect(session.visibility(phase: .active, captured: false) == .visible)
    }

    @Test func failedOrCancelledAuthenticationStaysLockedUntilSuccessfulRetry() async {
        let session = WorkflowLock()
        session.lock()
        #expect(session.visibility(phase: .active, captured: false) == .protected)
        await session.unlock { _ in false }
        #expect(session.isLocked)
        #expect(session.errorMessage != nil)
        await session.unlock { _ in throw CancellationError() }
        #expect(session.isLocked)
        #expect(!session.isAuthenticating)
        await session.unlock { _ in true }
        #expect(!session.isLocked)
        #expect(session.errorMessage == nil)
    }

    @Test func interruptedUnlockCannotResumeANewlyLockedSession() async {
        let session = WorkflowLock()
        session.lock()
        await session.unlock { _ in
            session.lock()
            return true
        }
        #expect(session.isLocked)
        #expect(!session.isAuthenticating)
    }

    @Test func discardedImportsCannotRestoreAPhoto() async throws {
        let buffer = try RGBA8PixelBuffer(
            width: 16, height: 16, pixels: Data(repeating: 255, count: 1024)
        )
        let png = try SilkPNGCodec().encode(buffer)
        let create = PhotoImportModel()
        await create.importPhoto { png }
        #expect(create.importedPhoto != nil)
        await create.importPhoto {
            #expect(create.importedPhoto == nil)
            create.reset()
            return png
        }
        #expect(create.importedPhoto == nil)
        #expect(!create.isImporting)
        #expect(create.errorMessage == nil)
    }
}
