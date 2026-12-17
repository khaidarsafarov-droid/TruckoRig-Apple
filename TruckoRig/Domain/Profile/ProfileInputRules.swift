import Foundation

/// GB-138 4.11: soft checks for the profile editor, same limits as Android.
/// Empty truck year and empty experience are allowed (not filled in yet).
public enum ProfileInputRules {
    public static let earliestTruckYear = 1970
    public static let maxExperienceYears = 70

    /// Next year's model plus one, like dealers sell.
    public static func latestTruckYear(now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.component(.year, from: now) + 2
    }

    public static func nameIsValid(given: String, family: String) -> Bool {
        !given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !family.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func truckYearIsValid(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let year = Int(digits) else { return false }
        return (earliestTruckYear...latestTruckYear(now: now, calendar: calendar)).contains(year)
    }

    public static func experienceIsValid(_ text: String) -> Bool {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let years = Int(digits) else { return false }
        return (0...maxExperienceYears).contains(years)
    }
}
