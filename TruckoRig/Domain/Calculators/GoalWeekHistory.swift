import Foundation

/// One closed reporting week on the goal screen (Android `GoalWeekRecord`).
public struct GoalWeekRecord: Equatable, Sendable {
    public var week: WeekRef
    public var label: String
    public var gross: Double
    public var met: Bool

    public init(week: WeekRef, label: String, gross: Double, met: Bool) {
        self.week = week
        self.label = label
        self.gross = gross
        self.met = met
    }
}

/// The six reporting weeks before the one on screen. The current week is not a row.
public enum GoalWeekHistory {
    public static let closedWeekCount = 6

    /// Newest closed week first. `met` uses the goal stored now, not a historical target.
    public static func records(
        grossByWeek: [WeekRef: Double],
        current: WeekRef,
        target: Double,
        calendar: TruckingWeek,
        label: (WeekRef) -> String
    ) -> [GoalWeekRecord] {
        (1...closedWeekCount).map { back in
            let week = calendar.shift(current, by: -back)
            let gross = grossByWeek[week] ?? 0
            return GoalWeekRecord(
                week: week,
                label: label(week),
                gross: gross,
                met: target > 0 && gross >= target
            )
        }
    }

    /// Hidden until at least one of those weeks earned something.
    public static func showsCard(_ records: [GoalWeekRecord]) -> Bool {
        records.contains { $0.gross > 0 }
    }
}
