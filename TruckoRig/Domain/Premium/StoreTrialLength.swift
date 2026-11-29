import Foundation

/// Length of the App Store free trial (introductory offer) of one plan.
///
/// Read from StoreKit (`Product.SubscriptionOffer.period` × `periodCount`) when the App Store
/// returns it. The fallbacks below match what the owner set in App Store Connect and are used
/// only while StoreKit has not said otherwise.
public struct StoreTrialLength: Equatable, Sendable {
    public enum Unit: String, Sendable {
        case day, week, month, year
    }

    public var value: Int
    public var unit: Unit

    public init(value: Int, unit: Unit) {
        self.value = max(1, value)
        self.unit = unit
    }

    /// StoreKit gives a period (value + unit) repeated `periodCount` times.
    public init(periodValue: Int, unit: Unit, periodCount: Int) {
        self.init(value: max(1, periodValue) * max(1, periodCount), unit: unit)
    }

    /// Whole months for month and year offers; `nil` for days and weeks.
    public var months: Int? {
        switch unit {
        case .month: return value
        case .year: return value * 12
        case .day, .week: return nil
        }
    }

    /// Days for day and week offers (a 2-week offer reads «14 дней»).
    public var days: Int {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        }
    }

    /// 7-day free trial on `premium_monthly_subscription` (decision 29.11.2026).
    public static let monthlyFallback = StoreTrialLength(value: 7, unit: .day)
    /// 14-day free trial on `premium_yearly_subscription` (decision 29.11.2026).
    public static let annualFallback = StoreTrialLength(value: 14, unit: .day)

    public static func fallback(for plan: PremiumPlan) -> StoreTrialLength {
        switch plan {
        case .monthly: return monthlyFallback
        case .annual: return annualFallback
        }
    }

    /// StoreKit's value when present, else the plan's fallback.
    public static func resolved(_ store: StoreTrialLength?, plan: PremiumPlan) -> StoreTrialLength {
        store ?? fallback(for: plan)
    }
}
