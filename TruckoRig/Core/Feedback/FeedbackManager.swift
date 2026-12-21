import AudioToolbox
import UIKit

/// Plays the sound and haptic for an app event when the Settings switches allow it.
@MainActor
enum FeedbackManager {

    /// Set once by `AppState`; nil in previews and extensions, which then stay silent.
    static weak var settings: AppSettings?

    /// System sounds respect the ring/silent switch, like Android's notification tone.
    private static let loadAddedSoundID: SystemSoundID = 1057
    private static let goalReachedSoundID: SystemSoundID = 1025

    static func play(_ event: FeedbackEvent) {
        guard let settings, !UITestLaunch.isEnabled else { return }
        if let sound = FeedbackPolicy.sound(for: event, soundEnabled: settings.soundEnabled) {
            play(sound)
        }
        if let haptic = FeedbackPolicy.haptic(for: event, vibrationEnabled: settings.vibrationEnabled) {
            play(haptic)
        }
    }

    /// Called from a background context (Telegram, share import).
    nonisolated static func post(_ event: FeedbackEvent) {
        Task { @MainActor in play(event) }
    }

    static func previewSound() {
        play(FeedbackEvent.loadAdded)
    }

    static func previewVibration() {
        play(.tick)
    }

    /// Goal reached once per week and goal amount. Returns true the first time this win is recorded.
    @discardableResult
    static func goalReachedIfNew(
        weekNumber: Int,
        year: Int,
        goalAmount: Double,
        defaults: UserDefaults = .standard
    ) -> Bool {
        let key = FeedbackPolicy.celebrationKey(weekNumber: weekNumber, year: year, goalAmount: goalAmount)
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        play(FeedbackEvent.goalReached)
        return true
    }

    private static func play(_ sound: FeedbackSound) {
        switch sound {
        case .loadAdded: AudioServicesPlaySystemSound(loadAddedSoundID)
        case .goalReached: AudioServicesPlaySystemSound(goalReachedSoundID)
        }
    }

    private static func play(_ haptic: FeedbackHaptic) {
        switch haptic {
        case .tick: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .confirm: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .goalReached: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
