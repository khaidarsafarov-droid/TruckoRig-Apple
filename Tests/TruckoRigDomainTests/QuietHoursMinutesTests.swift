import XCTest
@testable import TruckoRigDomain

/// Quiet hours in minutes, matching Android GB-137 (quiet_hours_start_min / quiet_hours_end_min).
final class QuietHoursMinutesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    func testLegacyHoursBecomeMinutesAndMinutesStay() {
        XCTAssertEqual(QuietHours.fromLegacyStorage(22), 1_320)
        XCTAssertEqual(QuietHours.fromLegacyStorage(0), 0)
        XCTAssertEqual(QuietHours.fromLegacyStorage(1_350), 1_350)
        XCTAssertEqual(QuietHours.fromLegacyStorage(5_000), 1_439)
        XCTAssertEqual(QuietHours.fromLegacyStorage(-3), 0)
    }

    /// Carbon review: 00:01-00:23 came back as 01:00-23:00 because 1...23 minutes read as hours.
    func testBackupMinutesKeyWinsOverLegacyHours() {
        XCTAssertEqual(QuietHours.fromBackup(minutes: 1, legacy: 1), 1)
        XCTAssertEqual(QuietHours.fromBackup(minutes: 23, legacy: 23), 23)
        XCTAssertEqual(QuietHours.fromBackup(minutes: 0, legacy: 0), 0)
        XCTAssertEqual(QuietHours.fromBackup(minutes: 5_000, legacy: nil), 1_439)
        XCTAssertEqual(QuietHours.fromBackup(minutes: nil, legacy: 22), 1_320)
        XCTAssertEqual(QuietHours.fromBackup(minutes: nil, legacy: 1_350), 1_350)
        XCTAssertNil(QuietHours.fromBackup(minutes: nil, legacy: nil))
    }

    func testBackupCodecRoundTripsQuietMinutesKeys() throws {
        let settings = BackupAppSettings(
            quietHoursEnabled: true,
            quietHoursStart: 1,
            quietHoursEnd: 23,
            quietHoursStartMinutes: 1,
            quietHoursEndMinutes: 23
        )
        let json = BackupDataCodec.encode(BackupData(appSettings: settings))
        let decoded = try XCTUnwrap(try BackupDataCodec.decode(json).appSettings)
        XCTAssertEqual(decoded.quietHoursStartMinutes, 1)
        XCTAssertEqual(decoded.quietHoursEndMinutes, 23)
        let start = QuietHours.fromBackup(minutes: decoded.quietHoursStartMinutes, legacy: decoded.quietHoursStart)
        XCTAssertEqual(start, 1)
    }

    func testHalfHourWindowWrapsMidnight() {
        func quiet(_ now: Int) -> Bool {
            QuietHours.isActive(nowMinutes: now, startMinutes: 22 * 60 + 30, endMinutes: 6 * 60 + 15, enabled: true)
        }
        XCTAssertFalse(quiet(22 * 60 + 29))
        XCTAssertTrue(quiet(22 * 60 + 30))
        XCTAssertTrue(quiet(6 * 60 + 14))
        XCTAssertFalse(quiet(6 * 60 + 15))
    }

    func testFireTimeMovesToExactEndMinute() {
        let fire = date(16, 23, 10)
        let adjusted = QuietHours.adjustedFireDate(
            fire, startMinutes: 22 * 60 + 30, endMinutes: 6 * 60 + 15, enabled: true, calendar: calendar
        )
        XCTAssertEqual(adjusted, date(17, 6, 15))
        let outside = date(16, 22, 20)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(
                outside, startMinutes: 22 * 60 + 30, endMinutes: 6 * 60 + 15, enabled: true, calendar: calendar
            ),
            outside
        )
    }

    func testHourFormMatchesMinuteForm() {
        for hour in 0..<24 {
            XCTAssertEqual(
                QuietHours.isActive(nowHour: hour, startHour: 22, endHour: 7, enabled: true),
                QuietHours.isActive(nowMinutes: hour * 60, startMinutes: 1_320, endMinutes: 420, enabled: true)
            )
        }
    }
}
