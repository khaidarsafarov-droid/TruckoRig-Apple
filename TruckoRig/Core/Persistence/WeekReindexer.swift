import Foundation

/// Refiles every row into reporting weeks after the week-start preference changes.
///
/// Week numbers are cached on each row so the journal and goal screens can query them directly.
/// Changing the week start invalidates every one of those caches at once — without this, a driver
/// switching from Sunday to Monday would see weeks that no longer match their settlements.
@MainActor
enum WeekReindexer {

    struct Report: Equatable {
        var loads = 0
        var paychecks = 0
    }

    /// Only rows whose week moved are written, all in one transaction (GB-138 4.4): a long journal
    /// no longer pays one commit per row on the main thread, and unchanged rows are not re-uploaded.
    @discardableResult
    static func reindex(in database: AppDatabase, week: TruckingWeek) throws -> Report {
        var movedLoads: [Load] = []
        for load in try database.loads() {
            let before = WeekRef(weekNumber: load.weekNumber, year: load.year)
            load.refreshDerivedFields(week: week)
            if WeekRef(weekNumber: load.weekNumber, year: load.year) != before { movedLoads.append(load) }
        }

        var movedPaychecks: [Paycheck] = []
        for paycheck in try database.fetchGraph().paychecks {
            let before = WeekRef(weekNumber: paycheck.weekNumber, year: paycheck.year)
            paycheck.refreshWeek(week: week)
            if WeekRef(weekNumber: paycheck.weekNumber, year: paycheck.year) != before {
                movedPaychecks.append(paycheck)
            }
        }

        try database.saveAll(loads: movedLoads, paychecks: movedPaychecks)
        return Report(loads: movedLoads.count, paychecks: movedPaychecks.count)
    }
}
