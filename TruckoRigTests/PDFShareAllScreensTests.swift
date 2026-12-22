import PDFKit
import UIKit
import XCTest
@testable import TruckoRig

/// Verifies the shared US Letter PDF engine, file helper, and all 7 screen PDF builders:
/// valid %PDF- headers, page counts, Cyrillic UTF-8 rendering, exact totals, and section filtering.
final class PDFShareAllScreensTests: XCTestCase {

    // MARK: - Core Engine & Files

    func testPDFEngineRendersCyrillicRepeatingHeadersAndFooters() throws {
        let rows = (1...65).map { idx in
            [
                "2026-12-\(String(format: "%02d", (idx % 28) + 1))",
                "Рейс №\(idx) — Чикаго → Даллас",
                "$\(idx * 100)",
            ]
        }
        let spec = PDFReportSpec(
            title: "Отчёт водителя TruckoRig",
            subtitle: "Декабрь 2026",
            metadata: [PDFKeyValue(label: "Водитель", value: "Хайдар Сафаров")],
            kpiCards: [
                PDFKpi(label: "Итого", value: "$12,345.67"),
                PDFKpi(label: "Рейсы", value: "65"),
            ],
            sections: [
                .table(
                    title: "Список рейсов",
                    headers: ["Дата", "Маршрут", "Сумма"],
                    weights: [0.22, 0.56, 0.22],
                    alignments: [.left, .left, .right],
                    rows: rows,
                    totalRow: ["Итого", "65", "$12,345.67"]
                ),
            ],
            footerNote: "Только на этом устройстве",
            pageLabelFormat: "Page %d of %d"
        )
        let data = PDFEngine.render(spec)
        XCTAssertTrue(data.starts(with: Data("%PDF-".utf8)))

        let doc = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 2)
        let box = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 612, accuracy: 0.5)
        XCTAssertEqual(box.height, 792, accuracy: 0.5)

        let page0 = doc.page(at: 0)?.string ?? ""
        let page1 = doc.page(at: 1)?.string ?? ""
        XCTAssertTrue(page0.contains("Отчёт водителя TruckoRig"))
        XCTAssertTrue(page0.contains("Хайдар Сафаров"))
        XCTAssertTrue(page0.contains("Маршрут"))
        XCTAssertTrue(page1.contains("Маршрут"), "Table header must repeat on page 2")
        XCTAssertTrue(page0.contains("Page 1 of \(doc.pageCount)"))
        XCTAssertTrue(page1.contains("Page 2 of \(doc.pageCount)"))
    }

    func testPDFShareFilesWritesNormalizedFilename() throws {
        let sample = PDFEngine.render(PDFReportSpec(title: "Sample"))
        let url = try PDFShareFiles.write(data: sample, fileName: "TruckoRig Test Report 2026")
        XCTAssertTrue(url.lastPathComponent.hasSuffix(".pdf"))
        XCTAssertFalse(url.lastPathComponent.contains(" "))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - 1. Journal Period Report Preview

    func testJournalPeriodReportProducesPreviewItem() throws {
        let zone = TimeZone(identifier: "America/New_York") ?? .current
        let week = TruckingWeek(weekStart: .sunday, timeZone: zone)
        let day = Date()
        let ref = week.week(for: day)
        let request = PeriodReportRequest(
            driverName: "Khaidar",
            scope: .week(ref),
            loads: [
                PeriodReportLoadInput(
                    tripId: "T-JOURNAL-1",
                    rate: 2450,
                    loadedMiles: 820,
                    emptyMiles: 30,
                    filedOn: day,
                    pickupAt: day,
                    deliveryAt: day,
                    finishAt: day,
                    weekNumber: ref.weekNumber,
                    year: ref.year,
                    origin: "Chicago, IL",
                    destination: "Dallas, TX",
                    equipmentCode: "DRY_VAN",
                    source: .relay,
                    isDispute: false,
                    disputeCompleted: false,
                    notes: [],
                    penalties: [],
                    isCancelled: false
                ),
            ],
            fuel: [],
            expenses: [],
            weeklyGoal: 3000,
            generatedAt: day,
            language: .english,
            measurementSystem: .miles,
            week: week
        )
        let prepared = PeriodReportShare.prepare(request, format: .pdf)
        let item = try XCTUnwrap(try PeriodReportShare.previewItem(for: prepared))
        let doc = try XCTUnwrap(PDFDocument(url: item.url))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 1)
        XCTAssertTrue(allText(doc).contains("T-JOURNAL-1"))
    }

    // MARK: - 2. Analytics / My Numbers PDF

    func testAnalyticsPDFIncludesTotalsRoutesAndUnits() throws {
        let anchor = try XCTUnwrap(FinanceDate(year: 2026, month: 12, day: 15))
        let records = FinanceRecords(
            loads: [
                FinanceLoad(
                    id: "L1",
                    tripId: "T-AN-1",
                    loadDate: anchor,
                    rateCents: 320_000,
                    loadedMiles: 1000,
                    penaltiesCents: 0
                ),
            ],
            fuel: [
                FinanceFuel(id: "F1", fillDate: anchor, totalCents: 65_000, gallons: 160),
            ],
            expenses: [],
            maintenance: [],
            paychecks: []
        )
        let page = MyNumbersPage.build(records, kind: .month, anchor: anchor, step: 0, weekStart: .sunday)
        let summary = AnalyticsSummary(
            totalLoads: 1,
            totalGross: 3200,
            totalMiles: 1000,
            avgRpm: 3.20,
            avgPerLoad: 3200,
            bestWeek: nil
        )
        let finance = PeriodFinance(paycheckTotal: 0, dieselTotal: 650, dieselGallons: 160, dieselSavings: 45)
        let routes = [
            AnalyticsReportRoute(label: "Chicago, IL → Atlanta, GA", gross: 3200, miles: 1000, rpm: 3.20, loadCount: 1),
        ]
        let days = [AnalyticsReportDay(label: "Tue", gross: 3200, loadCount: 1)]
        let labels = AnalyticsExportLabels(
            appName: "TruckoRig",
            title: "My Numbers",
            periodLine: "Dec 2026",
            ownerLabel: "Driver",
            ownerName: "Иван Петров",
            summarySection: "Summary",
            totalLoads: "Loads",
            totalGross: "Gross",
            totalMiles: "Miles",
            avgRpm: "Avg RPM",
            avgPerLoad: "Avg / Load",
            bestWeek: "Best Week",
            financeSection: "Finance",
            paycheck: "Paychecks",
            diesel: "Diesel",
            gallons: "Gallons",
            avgPrice: "Avg Price",
            savings: "Savings",
            weeklySection: "Weekly",
            routesSection: "Top Routes",
            dailySection: "Weekdays",
            weekColumn: "Week",
            yearColumn: "Year",
            amountColumn: "Amount",
            milesColumn: "Miles",
            loadsColumn: "Loads",
            routeColumn: "Route",
            rpmColumn: "RPM",
            dayColumn: "Day",
            empty: "Empty"
        )
        let netLabels = MyNumbersExportLines.Labels(
            section: "Operating Net",
            net: "Est. Net",
            gross: "Gross",
            fuel: "Fuel",
            other: "Other",
            maintenance: "Maintenance",
            penalties: "Penalties",
            netPerMile: "Net/mi",
            costPerMile: "Cost/mi",
            fuelPerMile: "Fuel/mi",
            mpg: "MPG",
            paychecks: "Paychecks",
            noCosts: "No costs"
        )
        let data = AnalyticsPDFMapper.pdfData(
            page: page,
            summary: summary,
            finance: finance,
            weeks: [],
            routes: routes,
            days: days,
            labels: labels,
            netLabels: netLabels,
            system: .miles
        )
        XCTAssertTrue(data.starts(with: Data("%PDF-".utf8)))
        let doc = try XCTUnwrap(PDFDocument(data: data))
        let text = allText(doc)
        XCTAssertTrue(text.contains("Иван Петров"))
        XCTAssertTrue(text.contains("Chicago, IL → Atlanta, GA"))
        XCTAssertTrue(text.contains("$3,200"))
        XCTAssertTrue(text.contains("$650"))
    }

    // MARK: - 3. Paycheck PDF

    func testPaycheckPDFRendersWrappedMultiPageTable() throws {
        let week = TruckingWeek(weekStart: .sunday)
        let now = Date()
        let ref = week.week(for: now)
        let items = (1...35).map { idx in
            PaycheckFigures(
                id: "P-\(idx)",
                week: ref,
                depositDate: now,
                net: 2500,
                gross: 3000,
                deductions: 500,
                miles: 1200,
                company: "Freight Carrier #\(idx)"
            )
        }
        let data = PaycheckPDFMapper.pdfData(items, title: "YTD 2026", trucking: week, system: .miles)
        XCTAssertTrue(data.starts(with: Data("%PDF-".utf8)))
        let doc = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 2)
        let text = allText(doc)
        XCTAssertTrue(text.contains("Freight Carrier #1"))
        XCTAssertTrue(text.contains("Freight Carrier #35"))
        XCTAssertTrue(text.contains("$87,500"))
    }

    // MARK: - 4. Misc Expenses PDF

    func testExpensePDFWrapsLongNotesAndShowsSummary() throws {
        let day = try XCTUnwrap(FinanceDate(year: 2026, month: 12, day: 10))
        let longNote = "Оплата платной дороги I-95 и весовой станции возле Ньюарка с длинным комментарием"
        let rows = [
            ExpenseRecordRules.CsvRow(
                date: day,
                createdAtMillis: 1,
                category: .tolls,
                description: longNote,
                amountCents: 12_450,
                reimbStatus: .none,
                loadRef: "T-EXP-99",
                receiptFileName: nil
            ),
            ExpenseRecordRules.CsvRow(
                date: day,
                createdAtMillis: 2,
                category: .lumper,
                description: "Warehouse unload",
                amountCents: 25_000,
                reimbStatus: .pending,
                loadRef: "T-EXP-99",
                receiptFileName: nil
            ),
        ]
        let summary = ExpenseSummary(
            myCostCents: 12_450,
            pendingCents: 25_000,
            reimbursedCents: 0,
            totalLoggedCents: 37_450,
            entryCount: 2,
            byCategoryAllStatusesCents: [.tolls: 12_450, .lumper: 25_000]
        )
        let data = ExpensePDFMapper.pdfData(title: "December 2026", summary: summary, rows: rows)
        XCTAssertTrue(data.starts(with: Data("%PDF-".utf8)))
        let doc = try XCTUnwrap(PDFDocument(data: data))
        let text = allText(doc)
        XCTAssertTrue(text.contains("T-EXP-99"))
        XCTAssertTrue(text.contains("Ньюарка"))
        XCTAssertTrue(text.contains("$124.50"))
        XCTAssertTrue(text.contains("$374.50"))
    }

    // MARK: - 5. Tax Tracker / Accountant PDF

    func testTaxAccountantPDFHonorsSelectedSectionsOnly() throws {
        let input = AccountantWorkbookInput(
            year: 2026,
            loads: [
                AccountantWorkbookLoad(
                    date: "2026-05-01",
                    tripId: "T-TAX-1",
                    route: "PA → OH",
                    rate: MoneyCents(cents: 180_000),
                    miles: 450,
                    onDutyDays: 2
                ),
            ],
            diesel: [
                AccountantWorkbookDiesel(
                    weekNumber: 18,
                    year: 2026,
                    weekStartDate: "2026-04-26",
                    weekEndDate: "2026-05-02",
                    totalAmount: MoneyCents(cents: 52_000),
                    gallons: 130,
                    pricePerGallon: 4.00,
                    discountPricePerGallon: 3.80,
                    location: "Love's Carlisle PA"
                ),
            ],
            perDiemDates: ["2026-05-01", "2026-05-02"],
            maintenance: [
                AccountantWorkbookMaintenance(
                    serviceDate: "2026-05-03",
                    serviceName: "PM Oil Change",
                    description: "DD15 filters",
                    amount: MoneyCents(cents: 48_000)
                ),
            ],
            expenses: [
                AccountantWorkbookExpense(
                    date: "2026-05-04",
                    description: "CAT Scale ticket",
                    amount: MoneyCents(cents: 1_350),
                    status: "none"
                ),
            ],
            grossIncome: 1800,
            paychecks: [],
            manualPerDiemDates: ["2026-05-02"],
            payments: [],
            estimatedTaxCents: 31_000
        )

        // Select ONLY loads + maintenance; diesel & expenses must be omitted.
        let subsetData = TaxAccountantPDFMapper.pdfData(input: input, sections: [.loads, .maintenance])
        XCTAssertTrue(subsetData.starts(with: Data("%PDF-".utf8)))
        let subsetDoc = try XCTUnwrap(PDFDocument(data: subsetData))
        let subsetText = allText(subsetDoc)
        XCTAssertTrue(subsetText.contains("T-TAX-1"))
        XCTAssertTrue(subsetText.contains("PM Oil Change"))
        XCTAssertFalse(subsetText.contains("Love's Carlisle PA"))
        XCTAssertFalse(subsetText.contains("CAT Scale ticket"))

        // Select ALL sections -> every section present.
        let allData = TaxAccountantPDFMapper.pdfData(input: input, sections: [.all])
        let allDoc = try XCTUnwrap(PDFDocument(data: allData))
        let fullText = allText(allDoc)
        XCTAssertTrue(fullText.contains("T-TAX-1"))
        XCTAssertTrue(fullText.contains("Love's Carlisle PA"))
        XCTAssertTrue(fullText.contains("PM Oil Change"))
        XCTAssertTrue(fullText.contains("CAT Scale ticket"))
    }

    // MARK: - 6. Settings — All Loads PDF

    func testAllLoadsPDFHandlesMultiPageExport() throws {
        let rows = (1...55).map { idx in
            AllLoadsPDFRow(
                dateISO: "2026-11-\(String(format: "%02d", (idx % 28) + 1))",
                tripId: "TRIP-\(idx)",
                route: "Harrisburg, PA → Columbus, OH",
                equipment: "Dry Van",
                drivenMiles: 400,
                totalRate: 1200,
                ratePerMile: 3.00,
                status: "Active"
            )
        }
        let data = AllLoadsPDFMapper.pdfData(rows: rows, system: .miles)
        XCTAssertTrue(data.starts(with: Data("%PDF-".utf8)))
        let doc = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 2)
        let text = allText(doc)
        XCTAssertTrue(text.contains("TRIP-1"))
        XCTAssertTrue(text.contains("TRIP-55"))
        XCTAssertTrue(text.contains("$66,000"))
    }

    // MARK: - 7. Load Detail PDF (with & without attachments)

    func testLoadDetailPDFWorksWithZeroAttachmentsAndAppendsImages() throws {
        let snapshot = LoadDetailPDFSnapshot(
            tripId: "RELAY-7788",
            dateText: "Dec 21, 2026",
            status: "Active",
            route: "Allentown, PA → Charlotte, NC",
            equipment: "Dry Van",
            broker: "Amazon Relay",
            pickupWindow: "08:00-10:00",
            deliveryWindow: "18:00-20:00",
            totalRate: 2150,
            loadedMiles: 560,
            deadheadMiles: 40,
            drivenMiles: 600,
            ratePerMile: 3.58,
            stops: [
                LoadDetailPDFStop(
                    typeLabel: "PU",
                    stopNumber: 1,
                    facility: "ABE4",
                    address: "Allentown, PA 18106",
                    schedule: "Dec 21, 2026 EST",
                    note: "Drop & hook"
                ),
                LoadDetailPDFStop(
                    typeLabel: "DEL",
                    stopNumber: 2,
                    facility: "CLT2",
                    address: "Charlotte, NC 28214",
                    schedule: "Dec 21, 2026 EST",
                    note: "Получить печать POD"
                ),
            ],
            penalties: [LoadDetailPDFPenalty(summary: "Late fee", amount: 50)],
            isDispute: false,
            disputeCompleted: false,
            disputeAmount: nil,
            attachmentCount: 0
        )

        let baseData = LoadDetailPDFMapper.pdfData(snapshot, system: .miles, attachmentURLs: [])
        XCTAssertTrue(baseData.starts(with: Data("%PDF-".utf8)))
        let baseDoc = try XCTUnwrap(PDFDocument(data: baseData))
        XCTAssertEqual(baseDoc.pageCount, 1)
        let text = allText(baseDoc)
        XCTAssertTrue(text.contains("RELAY-7788"))
        XCTAssertTrue(text.contains("Amazon Relay"))
        XCTAssertTrue(text.contains("Получить печать POD"))
        XCTAssertTrue(text.contains("$2,150"))

        // Verify appending an image attachment adds a second page.
        let imgURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_pod.png")
        let imgRenderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 120))
        let png = imgRenderer.pngData { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        }
        try png.write(to: imgURL)
        defer { try? FileManager.default.removeItem(at: imgURL) }

        let withAttachment = LoadDetailPDFMapper.pdfData(snapshot, system: .miles, attachmentURLs: [imgURL])
        let mergedDoc = try XCTUnwrap(PDFDocument(data: withAttachment))
        XCTAssertEqual(mergedDoc.pageCount, 2)
    }

    private func allText(_ document: PDFDocument) -> String {
        (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
    }
}
