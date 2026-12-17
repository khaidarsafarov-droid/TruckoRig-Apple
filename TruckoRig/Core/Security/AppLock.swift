import Foundation
import LocalAuthentication
import Observation

/// Optional Face ID / Touch ID / passcode lock (Android «Разблокировка биометрией», G4-02).
///
/// Locks at launch and after more than two minutes in the background (GB-138 3.8: a quick switch
/// to the navigator or a broker call does not ask again; the app switcher still shows the cover). Uses
/// `.deviceOwnerAuthentication`, so the device passcode always works as a fallback and a
/// driver can't be locked out by a failed face scan. Audit #77: the lock is only turned on
/// after a successful check, and turning it off needs one too.
@MainActor
@Observable
final class AppLock {

    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    /// The device passcode was removed after the lock was turned on. The app clears the setting.
    var onPasscodeUnavailable: (() -> Void)?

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

    /// Same two minutes on Android and iOS.
    static let gracePeriod: TimeInterval = 120
    private var backgroundedAt: Date?

    /// The app left the screen unlocked: start the grace period.
    func noteBackground(enabled: Bool, now: Date = Date()) {
        guard enabled else { return }
        if !isLocked, backgroundedAt == nil { backgroundedAt = now }
    }

    /// Back on screen: lock when the grace period ran out.
    func lockIfGraceExpired(enabled: Bool, now: Date = Date()) {
        defer { backgroundedAt = nil }
        guard enabled, let backgroundedAt else { return }
        if now.timeIntervalSince(backgroundedAt) >= Self.gracePeriod { isLocked = true }
    }

    func unlock(reason: String) async {
        guard isLocked, !isAuthenticating else { return }
        if passcodeMissing() {
            isLocked = false
            onPasscodeUnavailable?()
            return
        }
        if await authenticate(reason: reason) {
            isLocked = false
        }
    }

    /// True when the device can no longer open the lock, including a passcode that was turned off.
    private func passcodeMissing() -> Bool {
        var error: NSError?
        let context = LAContext()
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            return false
        }
        // Only a passcode that was really turned off clears the lock. Any other policy error (a
        // temporary lockout, a system restriction) keeps the screen locked (GB-138 4.1).
        return error?.code == LAError.passcodeNotSet.rawValue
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
