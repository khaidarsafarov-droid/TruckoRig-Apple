import Foundation

/// All-time journal totals on the profile (Android `LoadStatsAgg` plus RPM).
public struct LifetimeTotals: Equatable, Sendable {
    public var loads: Int
    public var miles: Double
    public var income: Double
    public var rpm: Double

    public init(loads: Int, miles: Double, income: Double, rpm: Double) {
        self.loads = loads
        self.miles = miles
        self.income = income
        self.rpm = rpm
    }

    public static func make(loads: [LoadSummary]) -> LifetimeTotals {
        let totals = LoadTotals.of(loads)
        let rpm = totals.totalMiles > 0 ? totals.totalRate / totals.totalMiles : 0
        return LifetimeTotals(
            loads: totals.loadCount,
            miles: totals.totalMiles,
            income: totals.totalRate,
            rpm: rpm
        )
    }
}
