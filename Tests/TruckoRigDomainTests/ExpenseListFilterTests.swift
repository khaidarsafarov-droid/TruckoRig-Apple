import XCTest
@testable import TruckoRigDomain

final class ExpenseListFilterTests: XCTestCase {

    private func day(_ iso: String) throws -> FinanceDate { try XCTUnwrap(FinanceDate(iso: iso)) }

    private func row(
        _ iso: String = "2026-12-05",
        _ category: ExpenseCategory = .lumper,
        status: ReimbursementStatus = .pending,
        cents: Int64 = 17_500
    ) throws -> ExpenseListFilter.Row {
        ExpenseListFilter.Row(
            date: try day(iso),
            category: category,
            reimbStatus: status,
            description: "Columbus warehouse, door 4",
            categoryLabel: "Lumper",
            loadRef: "T5002",
            amountCents: cents
        )
    }

    func testSearchCoversDescriptionCategoryLoadRefAndAmount() throws {
        let lumper = try row()
        for query in ["columbus", "LUMPER", "t5002", "175", "175.00", "175,00", "$175", "door columbus"] {
            XCTAssertTrue(ExpenseListFilter.searchMatches(query, lumper), query)
        }
        for query in ["tolls", "T5003", "176", "columbus tolls"] {
            XCTAssertFalse(ExpenseListFilter.searchMatches(query, lumper), query)
        }
        XCTAssertTrue(ExpenseListFilter.searchMatches("   ", lumper))
    }

    func testWindowChipAndPendingPillCombine() throws {
        let window = FinanceWindow(start: try day("2026-12-01"), end: try day("2026-12-31"))
        var filter = ExpenseListFilter(window: window)
        XCTAssertTrue(filter.matches(try row()))
        XCTAssertFalse(filter.matches(try row("2026-11-30")))
        XCTAssertFalse(filter.narrowsList)

        filter.category = .tolls
        XCTAssertFalse(filter.matches(try row()))
        filter.category = .lumper
        filter.pendingOnly = true
        XCTAssertTrue(filter.matches(try row()))
        XCTAssertFalse(filter.matches(try row(status: .none)))
        XCTAssertTrue(filter.narrowsList)
    }

    func testReceiptZipHoldsTheCsvAndNumberedReceipts() throws {
        let first = ExpenseRecordRules.CsvRow(
            date: try day("2026-12-05"), createdAtMillis: 1, category: .scales, description: "CAT",
            amountCents: 1_550, reimbStatus: .none, loadRef: nil, receiptFileName: "a.jpg"
        )
        var second = first
        second.createdAtMillis = 2
        second.receiptFileName = "b.jpg"
        let zip = ExpenseExportArchive.zip(
            csvName: "TruckoRig_OtherExpenses_2026-12_20261211.csv",
            rows: [first, second],
            receipts: [
                ExpenseExportArchive.Receipt(row: second, data: Data([2])),
                ExpenseExportArchive.Receipt(row: first, data: Data([1])),
            ]
        )
        let files = try XCTUnwrap(ZipStore.storedFiles(in: zip))
        XCTAssertEqual(files.map(\.name), [
            "TruckoRig_OtherExpenses_2026-12_20261211.csv",
            "receipts/2026-12-05_scales_1550_1.jpg",
            "receipts/2026-12-05_scales_1550_2.jpg",
        ])
        XCTAssertEqual(files[1].data, Data([1]))
        XCTAssertEqual(files[0].data.prefix(3), Data([0xEF, 0xBB, 0xBF]))
    }
}
