import XCTest
@testable import TruckoRigDomain

final class ProfileInputRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_000_000) // Dec 2026
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    func testNameNeedsFirstOrLast() {
        XCTAssertTrue(ProfileInputRules.nameIsValid(given: "Ali", family: ""))
        XCTAssertTrue(ProfileInputRules.nameIsValid(given: " ", family: "Safarov"))
        XCTAssertFalse(ProfileInputRules.nameIsValid(given: " ", family: ""))
    }

    func testTruckYearRange() {
        XCTAssertTrue(ProfileInputRules.truckYearIsValid("", now: now, calendar: utc))
        XCTAssertTrue(ProfileInputRules.truckYearIsValid("2020", now: now, calendar: utc))
        XCTAssertTrue(ProfileInputRules.truckYearIsValid("2028", now: now, calendar: utc))
        XCTAssertFalse(ProfileInputRules.truckYearIsValid("2029", now: now, calendar: utc))
        XCTAssertFalse(ProfileInputRules.truckYearIsValid("1969", now: now, calendar: utc))
        XCTAssertFalse(ProfileInputRules.truckYearIsValid("abc", now: now, calendar: utc))
    }

    func testExperienceRange() {
        XCTAssertTrue(ProfileInputRules.experienceIsValid(""))
        XCTAssertTrue(ProfileInputRules.experienceIsValid("0"))
        XCTAssertTrue(ProfileInputRules.experienceIsValid("70"))
        XCTAssertFalse(ProfileInputRules.experienceIsValid("71"))
    }
}

/// GB-138 4.3: home state is a US state or DC code, same rule as Android.
final class HomeStateCodeTests: XCTestCase {
    func testCodesAreKeptUppercasedAndEverythingElseIsCleared() {
        XCTAssertEqual(USStates.homeStateCode(" pa "), "PA")
        XCTAssertEqual(USStates.homeStateCode("DC"), "DC")
        XCTAssertNil(USStates.homeStateCode("Pennsylvania"))
        XCTAssertNil(USStates.homeStateCode("RU"))
        XCTAssertNil(USStates.homeStateCode(""))
        XCTAssertNil(USStates.homeStateCode(nil))
        XCTAssertEqual(USStates.all.count, 51)
    }
}
