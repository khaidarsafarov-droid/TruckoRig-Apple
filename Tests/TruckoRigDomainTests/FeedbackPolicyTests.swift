import XCTest
@testable import TruckoRigDomain

final class FeedbackPolicyTests: XCTestCase {

    func testSoundOnlyOnLoadAddedAndGoal() {
        XCTAssertEqual(FeedbackPolicy.sound(for: .loadAdded, soundEnabled: true), .loadAdded)
        XCTAssertEqual(FeedbackPolicy.sound(for: .goalReached, soundEnabled: true), .goalReached)
        XCTAssertNil(FeedbackPolicy.sound(for: .navSelect, soundEnabled: true))
        XCTAssertNil(FeedbackPolicy.sound(for: .deleteGesture, soundEnabled: true))
        for event in FeedbackEvent.allCases {
            XCTAssertNil(FeedbackPolicy.sound(for: event, soundEnabled: false))
        }
    }

    func testHapticsFollowVibrationSwitch() {
        XCTAssertEqual(FeedbackPolicy.haptic(for: .loadAdded, vibrationEnabled: true), .tick)
        XCTAssertEqual(FeedbackPolicy.haptic(for: .navSelect, vibrationEnabled: true), .tick)
        XCTAssertEqual(FeedbackPolicy.haptic(for: .deleteGesture, vibrationEnabled: true), .confirm)
        XCTAssertEqual(FeedbackPolicy.haptic(for: .goalReached, vibrationEnabled: true), .goalReached)
        for event in FeedbackEvent.allCases {
            XCTAssertNil(FeedbackPolicy.haptic(for: event, vibrationEnabled: false))
        }
    }

    func testCelebrationKeyPerWeekAndGoal() {
        let key = FeedbackPolicy.celebrationKey(weekNumber: 48, year: 2026, goalAmount: 5000)
        XCTAssertEqual(key, "goal_celebrated_2026_48_500000")
        XCTAssertNotEqual(key, FeedbackPolicy.celebrationKey(weekNumber: 48, year: 2026, goalAmount: 5500))
        XCTAssertNotEqual(key, FeedbackPolicy.celebrationKey(weekNumber: 49, year: 2026, goalAmount: 5000))
    }
}
