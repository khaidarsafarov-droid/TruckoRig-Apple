import XCTest
@testable import TruckoRig

/// The preview is staged off the settings screen, and the journal stays put until Restore.
@MainActor
final class BackupRestoreSessionTests: XCTestCase {

    func testStageShowsCountsAndLeavesTheJournalUntilRestore() async throws {
        let source = try AppDatabase.ephemeral()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "restore-preview-\(UUID().uuidString)"))
        let settings = AppSettings(scope: .local, defaults: defaults)
        let identity = BackupIdentityStore(defaults: defaults)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let load = Load(
            tripId: "T-FILE",
            date: when,
            totalRate: 100,
            totalMiles: 10,
            updatedAt: when
        )
        try source.save(load)
        let paycheck = Paycheck(
            amount: 800,
            date: when,
            weekNumber: 1,
            year: 2026,
            grossAmount: 900,
            driverName: "Test Driver",
            rawText: "gross 900",
            sourceFileName: "pay.pdf"
        )
        try source.save(paycheck)
        let fill = Diesel(
            gallons: 40,
            totalCost: 160,
            pricePerGallon: 4,
            location: "Pilot",
            state: "NC",
            date: when,
            odometer: 10,
            rawText: "diesel",
            receiptFileName: nil,
            sourceFileName: nil
        )
        try source.save(fill)
        let exportedAt: Int64 = 1_800_000_000_000
        let file = try BackupService.exportFile(
            from: source,
            settings: settings,
            identity: identity,
            exportedAt: exportedAt
        )
        let preview = try BackupService.preview(data: file.data)
        XCTAssertEqual(preview.loadCount, 1)
        XCTAssertEqual(preview.paycheckCount, 1)
        XCTAssertEqual(preview.dieselCount, 1)

        let destination = try AppDatabase.ephemeral()
        let kept = Load(tripId: "T-KEEP", date: when, totalRate: 1, totalMiles: 1, updatedAt: when)
        try destination.save(kept)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("restore-preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = BackupRestoreSession(directory: folder)

        session.stage(data: file.data, database: destination)
        XCTAssertEqual(session.phase, .reading)
        await session.stagingTask?.value
        XCTAssertEqual(session.phase, .prompting(.replace))
        XCTAssertEqual(session.loadCount, 1)
        XCTAssertEqual(session.paycheckCount, 1)
        XCTAssertEqual(session.dieselCount, 1)
        XCTAssertTrue(session.stagedFileExists)
        XCTAssertEqual(try destination.fetchGraph().loads.map(\.tripId), ["T-KEEP"])

        // GB-138 5.15: the read runs in the background; dismissing meanwhile drops its result.
        session.stage(data: file.data, database: destination)
        let pending = session.stagingTask
        session.dismiss()
        await pending?.value
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.stagedFileExists)

        session.stage(data: file.data, database: destination)
        await session.stagingTask?.value
        session.dismiss()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.stagedFileExists)
        XCTAssertEqual(try destination.fetchGraph().loads.map(\.tripId), ["T-KEEP"])

        session.stage(data: file.data, database: destination)
        XCTAssertEqual(session.phase, .reading)
        await session.stagingTask?.value
        let mediaRoot = folder.appendingPathComponent("media", isDirectory: true)
        let context = BackupRestoreSession.Context(
            database: destination,
            settings: settings,
            identity: identity,
            media: MediaStore(scope: .local, root: mediaRoot),
            onReport: { _ in }
        )
        session.confirm(context)
        let task = try XCTUnwrap(session.restoreTask)
        await task.value
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.stagedFileExists)
        XCTAssertEqual(try destination.fetchGraph().loads.map(\.tripId), ["T-FILE"])
        XCTAssertEqual(try destination.fetchGraph().paychecks.count, 1)
        XCTAssertEqual(try destination.fetchGraph().diesel.count, 1)
    }
}
