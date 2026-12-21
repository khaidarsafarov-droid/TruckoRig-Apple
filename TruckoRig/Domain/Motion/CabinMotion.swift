import Foundation

/// Timing and gesture math for cabin motion. SwiftUI reads these numbers so Reduce Motion
/// and stagger caps stay the same on every screen.
public enum CabinMotion {

    /// Pressed control scale. Matches Android `PressScale` (0.96).
    public static let pressScale: Double = 0.96
    /// Background recede while a sheet or cover is open.
    /// Kept at 1 in the live UI so a presented form is not transformed; the dim carries the depth.
    public static let sheetScale: Double = 1
    /// Dim over the receded background.
    public static let sheetDim: Double = 0.28

    /// Delay between the first visible cards. Later cards share the cap.
    public static let staggerStepMs: Int = 30
    /// Long lists never wait past this delay.
    public static let staggerCapMs: Int = 180
    /// Card fade / rise duration.
    public static let staggerDurationMs: Int = 180
    /// How far a card rises on entrance, in points.
    public static let staggerRise: Double = 8

    /// Finger travel that dismisses a full-screen viewer.
    public static let dismissDistance: Double = 120
    /// Flick speed that dismisses even before `dismissDistance`.
    public static let dismissVelocity: Double = 900

    /// Celebration overlay lifetime.
    public static let celebrationMs: Int = 1_100
    /// Gold fleck count. Small so the burst stays cheap on the road.
    public static let celebrationFlecks: Int = 10

    public static func durationMs(reduceMotion: Bool, normalMs: Int) -> Int {
        reduceMotion ? 0 : max(0, normalMs)
    }

    public static func staggerDelayMs(index: Int, reduceMotion: Bool) -> Int {
        if reduceMotion { return 0 }
        let clamped = max(0, index)
        return min(staggerCapMs, clamped * staggerStepMs)
    }

    /// 0 at rest, 1 when the drag has reached the dismiss distance.
    public static func dismissProgress(translation: Double, distance: Double = dismissDistance) -> Double {
        guard distance > 0 else { return 0 }
        let down = max(0, translation)
        return min(1, down / distance)
    }

    public static func backdropOpacity(progress: Double, resting: Double = 1) -> Double {
        let clamped = min(1, max(0, progress))
        return resting * (1 - 0.55 * clamped)
    }

    public static func shouldDismiss(
        translation: Double,
        velocity: Double,
        horizontal: Double,
        distance: Double = dismissDistance,
        flick: Double = dismissVelocity
    ) -> Bool {
        let down = translation
        guard down > 0, down > abs(horizontal) else { return false }
        return down >= distance || velocity >= flick
    }

    public static func pressScale(pressed: Bool, reduceMotion: Bool) -> Double {
        if reduceMotion || !pressed { return 1 }
        return pressScale
    }

    public static func sheetScale(presented: Bool, reduceMotion: Bool) -> Double {
        if reduceMotion || !presented { return 1 }
        return sheetScale
    }
}

/// A short Peak-End win. The overlay is visual; haptics stay in `FeedbackManager`.
public enum CabinWin: String, Equatable, Sendable {
    case goalReached
    case loadCompleted
    case loadSaved
    case imported
}
