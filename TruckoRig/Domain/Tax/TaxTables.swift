import Foundation

/// Filing status (backup key `filingStatus`). Unknown or missing = `single`.
public enum FilingStatus: String, CaseIterable, Sendable, Codable {
    case single
    case marriedJoint = "married_joint"
    case headOfHousehold = "head_of_household"

    public init(key raw: String?) {
        self = raw.flatMap { FilingStatus(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) } ?? .single
    }

    public var key: String { rawValue }
}

/// One bracket: income up to `upToCents` (nil = no limit) taxed at `rateBp` basis points (2200 = 22%).
public struct TaxBracket: Equatable, Sendable {
    public var upToCents: Int64?
    public var rateBp: Int64

    public init(upToCents: Int64?, rateBp: Int64) {
        self.upToCents = upToCents
        self.rateBp = rateBp
    }
}

/// Federal figures for one year and filing status. All money is integer cents.
public struct TaxTable: Equatable, Sendable {
    public var year: Int
    public var filingStatus: FilingStatus
    public var standardDeductionCents: Int64
    public var oasdiWageBaseCents: Int64
    public var addlMedicareThresholdCents: Int64
    public var brackets: [TaxBracket]
}

/// Bundled IRS tables, the same values as Android `TaxTables`. Sources:
/// - 2024: Rev. Proc. 2023-34; 2025: Rev. Proc. 2024-40 with the OBBBA (P.L. 119-21) standard deduction;
///   2026: Rev. Proc. 2025-32.
/// - Social Security wage base (SSA): $168,600 / $176,100 / $184,500.
/// - Additional Medicare threshold (Form 8959): $200,000 single and HOH, $250,000 married joint.
public enum TaxTables {
    private static func dollars(_ value: Int64) -> Int64 { value * 100 }

    private static func table(
        _ year: Int,
        _ status: FilingStatus,
        std: Int64,
        wageBase: Int64,
        limits: [Int64]
    ) -> TaxTable {
        let rates: [Int64] = [1000, 1200, 2200, 2400, 3200, 3500]
        var brackets = zip(limits, rates).map { TaxBracket(upToCents: dollars($0), rateBp: $1) }
        brackets.append(TaxBracket(upToCents: nil, rateBp: 3700))
        return TaxTable(
            year: year,
            filingStatus: status,
            standardDeductionCents: dollars(std),
            oasdiWageBaseCents: dollars(wageBase),
            addlMedicareThresholdCents: status == .marriedJoint ? dollars(250_000) : dollars(200_000),
            brackets: brackets
        )
    }

    public static let all: [TaxTable] = [
        table(2024, .single, std: 14_600, wageBase: 168_600,
              limits: [11_600, 47_150, 100_525, 191_950, 243_725, 609_350]),
        table(2024, .marriedJoint, std: 29_200, wageBase: 168_600,
              limits: [23_200, 94_300, 201_050, 383_900, 487_450, 731_200]),
        table(2024, .headOfHousehold, std: 21_900, wageBase: 168_600,
              limits: [16_550, 63_100, 100_500, 191_950, 243_700, 609_350]),
        table(2025, .single, std: 15_750, wageBase: 176_100,
              limits: [11_925, 48_475, 103_350, 197_300, 250_525, 626_350]),
        table(2025, .marriedJoint, std: 31_500, wageBase: 176_100,
              limits: [23_850, 96_950, 206_700, 394_600, 501_050, 751_600]),
        table(2025, .headOfHousehold, std: 23_625, wageBase: 176_100,
              limits: [17_000, 64_850, 103_350, 197_300, 250_500, 626_350]),
        table(2026, .single, std: 16_100, wageBase: 184_500,
              limits: [12_400, 50_400, 105_700, 201_775, 256_225, 640_600]),
        table(2026, .marriedJoint, std: 32_200, wageBase: 184_500,
              limits: [24_800, 100_800, 211_400, 403_550, 512_450, 768_700]),
        table(2026, .headOfHousehold, std: 24_150, wageBase: 184_500,
              limits: [17_700, 67_450, 105_700, 201_750, 256_200, 640_600]),
    ]

    public static var firstYear: Int { all.map(\.year).min() ?? 2024 }
    public static var latestYear: Int { all.map(\.year).max() ?? 2026 }

    /// Table for `year`: older years use the oldest table, newer years the latest one.
    public static func table(for year: Int, status: FilingStatus) -> TaxTable {
        let clamped = min(max(year, firstYear), latestYear)
        return all.first { $0.year == clamped && $0.filingStatus == status } ?? all[0]
    }
}
