import Foundation

/// Journal rows -> `FinanceRecords`, the one input every net surface reads.
///
/// Each record goes by its OWN business date: loads by actual finish, else last delivery, else
/// load date (penalties ride with their load); fuel by `fillDateISO`; expenses by `dateISO`;
/// maintenance by `serviceDate`; paychecks by the work-week END date.
enum FinanceRecordsBuilder {
    static func records(
        loads: [Load],
        diesel: [Diesel],
        expenses: [MiscExpense],
        maintenance: [MaintenanceArchiveEntry],
        paychecks: [Paycheck],
        week: TruckingWeek,
        zone: TimeZone = .current
    ) -> FinanceRecords {
        FinanceRecords(
            loads: loads.map { financeLoad($0, zone: zone) },
            fuel: diesel.map { fill in
                FinanceFuel(
                    id: fill.id.uuidString,
                    fillDate: fill.fillDate,
                    totalCents: FinanceMetrics.cents(fromDollars: fill.totalCost),
                    gallons: fill.gallons > 0 ? fill.gallons : nil
                )
            },
            expenses: expenses.map(financeExpense),
            maintenance: maintenance.compactMap { entry in
                guard let day = FinanceDate(iso: String(entry.serviceDate.prefix(10))) else { return nil }
                return FinanceMaintenance(id: entry.id, serviceDate: day, amountCents: entry.amount.cents)
            },
            paychecks: paychecks.compactMap { paycheck in
                guard let end = week.endDate(of: paycheck.weekRef) ?? Optional(paycheck.date) else { return nil }
                return FinancePaycheck(
                    id: paycheck.id.uuidString,
                    weekEndDate: FinanceDate.of(date: end, zone: week.calendar.timeZone),
                    netCents: FinanceMetrics.cents(fromDollars: paycheck.amount),
                    grossCents: paycheck.grossAmount.map(FinanceMetrics.cents(fromDollars:))
                )
            }
        )
    }

    static func financeLoad(_ load: Load, zone: TimeZone = .current) -> FinanceLoad {
        let delivery = load.actualFinishDate ?? load.lastDeliveryAt
        return FinanceLoad(
            id: load.id.uuidString,
            tripId: load.tripId,
            loadDate: FinanceDate.of(date: load.date, zone: zone),
            deliveryDate: delivery.map { FinanceDate.of(date: $0, zone: zone) },
            rateCents: FinanceMetrics.cents(fromDollars: load.totalRate),
            loadedMiles: max(0, load.totalMiles),
            deadheadMiles: max(0, load.deadheadMiles),
            penaltiesCents: FinanceMetrics.cents(fromDollars: load.penaltiesTotal)
        )
    }

    static func financeExpense(_ expense: MiscExpense) -> FinanceExpense {
        FinanceExpense(
            id: expense.id.uuidString,
            date: expense.financeDate,
            amountCents: expense.amountCents,
            category: expense.category,
            reimbStatus: expense.reimbStatus,
            loadId: expense.loadId?.uuidString
        )
    }
}

extension WeekStartDay {
    var financeWeekStart: FinanceWeekStart { FinanceWeekStart(calendarWeekday: calendarWeekday) }
}

extension RecordCatalog {
    /// The whole journal as finance records, on the loads week-start.
    func financeRecords(week: TruckingWeek) -> FinanceRecords {
        FinanceRecordsBuilder.records(
            loads: loads,
            diesel: diesel,
            expenses: expenses,
            maintenance: maintenanceArchive,
            paychecks: paychecks,
            week: week
        )
    }
}
