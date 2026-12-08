import Foundation
import GRDB

/// Maintenance task and archive rows.
extension AppDatabase {
    static func fetchMaintenanceTasks(_ db: Database) throws -> [MaintenanceTask] {
        try Row.fetchAll(db, sql: "SELECT * FROM maintenance_task ORDER BY createdAt ASC").map(maintenanceTask(from:))
    }


    static func fetchMaintenanceArchive(_ db: Database) throws -> [MaintenanceArchiveEntry] {
        try Row.fetchAll(
            db,
            sql: "SELECT * FROM maintenance_archive ORDER BY serviceDate DESC, createdAt DESC"
        ).map(maintenanceArchive(from:))
    }


    static func upsert(_ db: Database, _ task: MaintenanceTask) throws {
        try execute(db, """
        INSERT INTO maintenance_task (
            id, title, startDate, reminderType, intervalMiles, odometerAtStart, dueDate,
            repeatIntervalDays, isCompleted, completedAt, notifiedAt, createdAt, updatedAt
        ) VALUES (\(marks(13)))
        ON CONFLICT(id) DO UPDATE SET
            title = excluded.title, startDate = excluded.startDate, reminderType = excluded.reminderType,
            intervalMiles = excluded.intervalMiles, odometerAtStart = excluded.odometerAtStart,
            dueDate = excluded.dueDate, repeatIntervalDays = excluded.repeatIntervalDays,
            isCompleted = excluded.isCompleted, completedAt = excluded.completedAt,
            notifiedAt = excluded.notifiedAt, createdAt = excluded.createdAt, updatedAt = excluded.updatedAt
        """, [
            task.id, task.title, task.startDate, task.reminderType.rawValue, task.intervalMiles,
            task.odometerAtStart, task.dueDate, task.repeatIntervalDays, task.isCompleted ? 1 : 0,
            task.completedAt, task.notifiedAt, task.createdAt, task.updatedAt,
        ])
    }


    static func upsert(_ db: Database, _ entry: MaintenanceArchiveEntry) throws {
        try execute(db, """
        INSERT INTO maintenance_archive (
            id, serviceName, serviceDate, description, amountCents, photoPath, ocrText, createdAt,
            odometerMiles, notes, category
        ) VALUES (\(marks(11)))
        ON CONFLICT(id) DO UPDATE SET
            serviceName = excluded.serviceName, serviceDate = excluded.serviceDate,
            description = excluded.description, amountCents = excluded.amountCents,
            photoPath = excluded.photoPath, ocrText = excluded.ocrText, createdAt = excluded.createdAt,
            odometerMiles = excluded.odometerMiles, notes = excluded.notes, category = excluded.category
        """, [
            entry.id, entry.serviceName, entry.serviceDate, entry.description, entry.amount.cents,
            entry.photoPath, entry.ocrText, entry.createdAt, entry.odometer, entry.notes, entry.category,
        ])
    }


    static func maintenanceTask(from row: Row) -> MaintenanceTask {
        let rawType = string(row, "reminderType") ?? MaintenanceReminderType.miles.rawValue
        return MaintenanceTask(
            id: string(row, "id") ?? UUID().uuidString,
            title: string(row, "title") ?? "",
            startDate: string(row, "startDate") ?? "",
            reminderType: MaintenanceReminderType(rawValue: rawType) ?? .miles,
            intervalMiles: double(row, "intervalMiles"),
            odometerAtStart: double(row, "odometerAtStart"),
            dueDate: string(row, "dueDate"),
            repeatIntervalDays: int(row, "repeatIntervalDays"),
            isCompleted: bool(row, "isCompleted"),
            completedAt: int64(row, "completedAt"),
            notifiedAt: int64(row, "notifiedAt"),
            createdAt: int64(row, "createdAt") ?? 0,
            updatedAt: int64(row, "updatedAt") ?? 0
        )
    }


    static func maintenanceArchive(from row: Row) -> MaintenanceArchiveEntry {
        MaintenanceArchiveEntry(
            id: string(row, "id") ?? UUID().uuidString,
            serviceName: string(row, "serviceName") ?? "",
            serviceDate: string(row, "serviceDate") ?? "",
            description: string(row, "description") ?? "",
            amount: MoneyCents(cents: int64(row, "amountCents") ?? 0),
            photoPath: string(row, "photoPath"),
            ocrText: string(row, "ocrText"),
            createdAt: int64(row, "createdAt") ?? 0,
            odometer: double(row, "odometerMiles"),
            notes: string(row, "notes"),
            category: string(row, "category")
        )
    }

    static func fetchMaintenanceArchive(
        _ db: Database,
        serviceDatePrefix prefix: String
    ) throws -> [MaintenanceArchiveEntry] {
        try Row.fetchAll(
            db,
            sql: """
            SELECT * FROM maintenance_archive
            WHERE serviceDate LIKE ?
            ORDER BY serviceDate DESC, createdAt DESC
            """,
            arguments: [prefix + "%"]
        ).map(maintenanceArchive(from:))
    }

    static func fetchTruckOdometer(_ db: Database) throws -> TruckOdometerState? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM truck_odometer WHERE id = 'truck'") else {
            return nil
        }
        return TruckOdometerState(
            reading: double(row, "reading") ?? 0,
            offsetMiles: double(row, "offsetMiles") ?? 0,
            calibratedAt: int64(row, "calibratedAt") ?? 0
        )
    }

    static func upsert(_ db: Database, _ state: TruckOdometerState) throws {
        try execute(db, """
        INSERT INTO truck_odometer (id, reading, offsetMiles, calibratedAt)
        VALUES (\(marks(4)))
        ON CONFLICT(id) DO UPDATE SET
            reading = excluded.reading, offsetMiles = excluded.offsetMiles,
            calibratedAt = excluded.calibratedAt
        """, ["truck", state.reading, state.offsetMiles, state.calibratedAt])
    }
}
