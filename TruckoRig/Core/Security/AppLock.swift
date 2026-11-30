import Foundation
import LocalAuthentication
import Observation

/// Optional Face ID / Touch ID / passcode lock (Android «Разблокировка биометрией», G4-02).
///
/// Locks when the app goes to the background and at launch. Uses
/// `.deviceOwnerAuthentication`, so the device passcode always works as a fallback and a
/// driver can't be locked out by a failed face scan. Audit #77: the lock is only turned on
/// after a successful check, and turning it off needs one too.
@MainActor
@Observable
final class AppLock {

    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false

    init(enabled: Bool) {
        isLocked = enabled
    }

    /// False when the device has no passcode set, so the lock could never be opened.
    static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    static var biometry: LABiometryType {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        return context.biometryType
    }

    func lockIfEnabled(_ enabled: Bool) {
        if enabled { isLocked = true }
    }

    func unlock(reason: String) async {
        guard isLocked, !isAuthenticating else { return }
        if await authenticate(reason: reason) {
            isLocked = false
        }
    }

    /// Turning the lock off must not leave the screen locked.
    func clear() {
        isLocked = false
    }

    func authenticate(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "action.cancel")
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Shows the lock cover in its own window above every sheet and full-screen cover, so an open
/// editor is hidden too.
@MainActor
final class AppLockWindow {
    private var window: UIWindow?

    func update(shown: Bool, content: () -> AnyView) {
        if shown {
            guard window == nil else { return }
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState != .unattached }) else { return }
            let host = UIHostingController(rootView: content())
            host.view.backgroundColor = .clear
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = host
            window.isHidden = false
            self.window = window
        } else {
            window?.isHidden = true
            window = nil
        }
    }
}
#endif
