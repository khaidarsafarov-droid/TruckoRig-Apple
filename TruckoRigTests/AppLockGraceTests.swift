import XCTest
@testable import TruckoRig

/// GB-138 3.8: two minutes in the background without asking again, then the lock comes back.
@MainActor
final class AppLockGraceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testShortSwitchStaysUnlocked() {
        let lock = AppLock(enabled: false)
        lock.noteBackground(enabled: true, now: start)
        lock.lockIfGraceExpired(enabled: true, now: start.addingTimeInterval(60))
        XCTAssertFalse(lock.isLocked)
    }

    func testLongerThanTheGracePeriodLocks() {
        let lock = AppLock(enabled: false)
        lock.noteBackground(enabled: true, now: start)
        lock.lockIfGraceExpired(enabled: true, now: start.addingTimeInterval(AppLock.gracePeriod + 1))
        XCTAssertTrue(lock.isLocked)
    }

    func testLockOffNeverLocks() {
        let lock = AppLock(enabled: false)
        lock.noteBackground(enabled: false, now: start)
        lock.lockIfGraceExpired(enabled: false, now: start.addingTimeInterval(3_600))
        XCTAssertFalse(lock.isLocked)
    }

    func testTheGraceClockRestartsAfterEachReturn() {
        let lock = AppLock(enabled: false)
        lock.noteBackground(enabled: true, now: start)
        lock.lockIfGraceExpired(enabled: true, now: start.addingTimeInterval(30))
        lock.noteBackground(enabled: true, now: start.addingTimeInterval(100))
        lock.lockIfGraceExpired(enabled: true, now: start.addingTimeInterval(160))
        XCTAssertFalse(lock.isLocked)
    }
}
