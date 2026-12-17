import XCTest
@testable import TruckoRig

/// GB-138 4.3 v17: valid codes kept (uppercased), anything else cleared.
@MainActor
final class HomeStateMigrationTests: XCTestCase {
    func testV17KeepsCodesAndClearsTheRest() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.camscanLinksMigration)
        let values: [String] = [" pa ", "Pennsylvania", "Russia", "dc"]
        for (index, value) in values.enumerated() {
            try probe.execute(
                """
                INSERT INTO profile (id, homeState, preferredLanguage, weeklyGoal, updatedAt)
                VALUES (?, ?, 'system', 0, 0)
                """,
                ["P\(index)", value]
            )
        }
        try probe.migrateRemaining()
        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.homeStateCodesMigration))
        XCTAssertEqual(try probe.rowCount(of: "profile"), 4)
        let states = try probe.homeStates()
        XCTAssertEqual(states["P0"], .some("PA"))
        XCTAssertEqual(states["P1"], .some(nil))
        XCTAssertEqual(states["P2"], .some(nil))
        XCTAssertEqual(states["P3"], .some("DC"))
    }
}
