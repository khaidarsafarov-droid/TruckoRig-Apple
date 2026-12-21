import XCTest
@testable import TruckoRigDomain

final class CabinMotionTests: XCTestCase {

    func testReduceMotionZerosDurationsAndStagger() {
        XCTAssertEqual(CabinMotion.durationMs(reduceMotion: true, normalMs: 180), 0)
        XCTAssertEqual(CabinMotion.durationMs(reduceMotion: false, normalMs: 180), 180)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 4, reduceMotion: true), 0)
        XCTAssertEqual(CabinMotion.pressScale(pressed: true, reduceMotion: true), 1)
        XCTAssertEqual(CabinMotion.sheetScale(presented: true, reduceMotion: true), 1)
    }

    func testStaggerUsesThirtyMillisecondsAndCapsLongLists() {
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 0, reduceMotion: false), 0)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 1, reduceMotion: false), 30)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 5, reduceMotion: false), 150)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 6, reduceMotion: false), 180)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: 40, reduceMotion: false), 180)
        XCTAssertEqual(CabinMotion.staggerDelayMs(index: -2, reduceMotion: false), 0)
    }

    func testPressAndSheetScaleStayInTheRequestedBand() {
        XCTAssertEqual(CabinMotion.pressScale(pressed: true, reduceMotion: false), 0.96)
        XCTAssertEqual(CabinMotion.pressScale(pressed: false, reduceMotion: false), 1)
        XCTAssertEqual(CabinMotion.sheetScale(presented: true, reduceMotion: false), 0.96)
        XCTAssertGreaterThanOrEqual(CabinMotion.sheetScale, 0.95)
        XCTAssertLessThanOrEqual(CabinMotion.sheetScale, 0.97)
        XCTAssertGreaterThanOrEqual(CabinMotion.pressScale, 0.96)
        XCTAssertLessThanOrEqual(CabinMotion.pressScale, 0.97)
    }

    func testDismissTracksDistanceAndFlickWithoutFiringOnSidewaysDrags() {
        XCTAssertEqual(CabinMotion.dismissProgress(translation: 0), 0)
        XCTAssertEqual(CabinMotion.dismissProgress(translation: 60), 0.5, accuracy: 0.001)
        XCTAssertEqual(CabinMotion.dismissProgress(translation: 240), 1)
        XCTAssertEqual(CabinMotion.backdropOpacity(progress: 0), 1)
        XCTAssertEqual(CabinMotion.backdropOpacity(progress: 1), 0.45, accuracy: 0.001)

        XCTAssertTrue(CabinMotion.shouldDismiss(translation: 130, velocity: 0, horizontal: 10))
        XCTAssertTrue(CabinMotion.shouldDismiss(translation: 40, velocity: 1_000, horizontal: 8))
        XCTAssertFalse(CabinMotion.shouldDismiss(translation: 40, velocity: 100, horizontal: 8))
        XCTAssertFalse(CabinMotion.shouldDismiss(translation: 140, velocity: 0, horizontal: 200))
        XCTAssertFalse(CabinMotion.shouldDismiss(translation: -40, velocity: 1_200, horizontal: 0))
    }

    func testCelebrationStaysBriefAndDoesNotLoop() {
        XCTAssertEqual(CabinMotion.celebrationMs, 1_100)
        XCTAssertLessThanOrEqual(CabinMotion.celebrationFlecks, 12)
        XCTAssertEqual(CabinWin.goalReached.rawValue, "goalReached")
    }
}
