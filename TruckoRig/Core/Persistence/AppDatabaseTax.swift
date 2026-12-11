import Foundation
import GRDB

/// Tax profile (one row, id 1) and recorded 1040-ES payments. Same columns as Android Room
/// `tax_profile` / `tax_payments` (MIGRATION_49_50); the prior-year maps are JSON text keyed by year.
extension AppDatabase {
    static let taxProfileMigration = "v13_tax_profile_payments"

    static func createTaxTables(_ db: Database) throws {
        try db.execute(sql: """
        CREATE TABLE IF NOT EXISTS tax_profile (
            id INTEGER PRIMARY KEY NOT NULL,
            driverType TEXT,
            filingStatus TEXT NOT NULL DEFAULT 'single',
            allowNetFallback INTEGER,
            quarterlyMode TEXT NOT NULL DEFAULT 'actual_ytd',
            priorYearTaxCentsByYear TEXT NOT NULL DEFAULT '{}',
            priorYearHighAgiByYear TEXT NOT NULL DEFAULT '{}'
        )
        """)
        try db.execute(sql: """
        CREATE TABLE IF NOT EXISTS tax_payments (
            id TEXT PRIMARY KEY NOT NULL,
            taxYear INTEGER NOT NULL,
            quarter INTEGER NOT NULL,
            amountCents INTEGER NOT NULL,
            paidDate TEXT NOT NULL,
            confirmationNote TEXT NOT NULL DEFAULT ''
        )
        """)
        try db.create(index: "index_tax_payments_taxYear", on: "tax_payments", columns: ["taxYear"], ifNotExists: true)
    }

    // MARK: Read

    /// `nil` when the driver never saved a profile (driver type is then inferred).
    static func fetchTaxSettings(_ db: Database) throws -> TaxSettings? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM tax_profile WHERE id = 1") else { return nil }
        let allow: Int? = row["allowNetFallback"]
        return TaxSettings(
            driverType: DriverType(key: row["driverType"]),
            filingStatus: FilingStatus(key: row["filingStatus"]),
            allowNetFallback: allow.map { $0 != 0 },
            quarterlyMode: QuarterlyMode(key: row["quarterlyMode"]),
            priorYearTaxCentsByYear: TaxProfileJSON.decodeCents(row["priorYearTaxCentsByYear"]),
            priorYearHighAgiByYear: TaxProfileJSON.decodeFlags(row["priorYearHighAgiByYear"])
        )
    }

    static func fetchTaxPayments(_ db: Database) throws -> [TaxPayment] {
        try Row.fetchAll(db, sql: "SELECT * FROM tax_payments ORDER BY taxYear, quarter, paidDate").map { row in
            TaxPayment(
                id: row["id"],
                taxYear: row["taxYear"],
                quarter: row["quarter"],
                amountCents: row["amountCents"],
                paidDate: row["paidDate"],
                confirmationNote: row["confirmationNote"] ?? ""
            )
        }
    }

    // MARK: Write

    static func upsertTaxSettings(_ db: Database, _ settings: TaxSettings) throws {
        try db.execute(
            sql: """
            INSERT OR REPLACE INTO tax_profile (
                id, driverType, filingStatus, allowNetFallback, quarterlyMode,
                priorYearTaxCentsByYear, priorYearHighAgiByYear
            ) VALUES (1, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                settings.driverType?.key,
                settings.filingStatus.key,
                settings.allowNetFallback.map { $0 ? 1 : 0 },
                settings.quarterlyMode.key,
                TaxProfileJSON.encode(settings.priorYearTaxCentsByYear.mapValues(String.init)),
                TaxProfileJSON.encode(settings.priorYearHighAgiByYear.mapValues { $0 ? "true" : "false" }),
            ]
        )
    }

    static func upsertTaxPayment(_ db: Database, _ payment: TaxPayment) throws {
        try db.execute(
            sql: """
            INSERT OR REPLACE INTO tax_payments (id, taxYear, quarter, amountCents, paidDate, confirmationNote)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                payment.id, payment.taxYear, payment.quarter, payment.amountCents,
                payment.paidDate, payment.confirmationNote,
            ]
        )
    }

    func saveTaxSettings(_ settings: TaxSettings) throws {
        try queue.write { db in try Self.upsertTaxSettings(db, settings) }
    }

    func saveTaxPayment(_ payment: TaxPayment) throws {
        try queue.write { db in try Self.upsertTaxPayment(db, payment) }
    }

    func deleteTaxPayment(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM tax_payments WHERE id = ?", arguments: [id])
        }
    }

    /// Backup restore: a profile in the file replaces the row; payments in the file replace all rows.
    static func applyTax(_ db: Database, settings: TaxSettings?, payments: [TaxPayment]?) throws {
        if let settings {
            try upsertTaxSettings(db, settings)
        }
        if let payments {
            try db.execute(sql: "DELETE FROM tax_payments")
            for payment in payments where payment.isValid {
                try upsertTaxPayment(db, payment)
            }
        }
    }
}

/// `{"2025":1234}` text for the prior-year maps. Values are written raw (numbers / booleans).
enum TaxProfileJSON {
    static func encode(_ rawValues: [Int: String]) -> String {
        let body = rawValues.sorted { $0.key < $1.key }.map { "\"\($0.key)\":\($0.value)" }
        return "{" + body.joined(separator: ",") + "}"
    }

    static func decodeCents(_ text: String?) -> [Int: Int64] {
        var result: [Int: Int64] = [:]
        for (key, value) in object(text) {
            if let year = Int(key), let number = value as? NSNumber { result[year] = number.int64Value }
        }
        return result
    }

    static func decodeFlags(_ text: String?) -> [Int: Bool] {
        var result: [Int: Bool] = [:]
        for (key, value) in object(text) {
            if let year = Int(key), let flag = value as? Bool { result[year] = flag }
        }
        return result
    }

    private static func object(_ text: String?) -> [String: Any] {
        guard let data = text?.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return parsed
    }
}
