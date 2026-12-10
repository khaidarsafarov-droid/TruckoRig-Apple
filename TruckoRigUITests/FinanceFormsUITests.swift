import XCTest

/// Salary, diesel, expenses, maintenance, and tax. Each one is saved, checked, edited or
/// removed, and the total on the screen has to move.
final class FinanceFormsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPaycheckCreateEditAndDeleteUpdatesTheTotal() {
        let app = UITestDriver.launch(self)
        UITestDriver.openTool(app, "qa.tool.paycheck", titles: ["Paychecks", "Зарплата"])
        UITestDriver.tap(app, "qa.paycheck.add")
        let amount = UITestDriver.field(app, "qa.paycheck.amount")
        XCTAssertTrue(amount.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.typeDigits(amount, "200", in: app)
        let company = UITestDriver.field(app, "qa.paycheck.company")
        XCTAssertTrue(UITestDriver.reveal(company, in: app), app.debugDescription)
        company.tap()
        company.typeText("QAHAUL")
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QAHAUL"), app.debugDescription)
        XCTAssertTrue(UITestDriver.waitForText(app, "200"), app.debugDescription)

        UITestDriver.tapRow(app, "qa.paycheck.row")
        let edited = UITestDriver.field(app, "qa.paycheck.amount")
        XCTAssertTrue(edited.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.replaceText(edited, "350", in: app)
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "350"), app.debugDescription)
        XCTAssertFalse(UITestDriver.contains(app, "200.00"))

        UITestDriver.swipeDelete(app, "qa.paycheck.row")
        let gone = NSPredicate { _, _ in
            UITestDriver.any(app, "qa.paycheck.row").exists == false
        }
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 6), .completed, app.debugDescription)
    }

    func testDieselCreateEditAndDeleteUpdatesTheTotal() {
        let app = UITestDriver.launch(self)
        UITestDriver.openTool(app, "qa.tool.diesel", titles: ["Diesel", "Дизель"])
        UITestDriver.tap(app, "qa.diesel.add")
        let gallons = UITestDriver.field(app, "qa.diesel.volume")
        XCTAssertTrue(gallons.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.typeDigits(gallons, "10", in: app)
        let price = UITestDriver.field(app, "qa.diesel.price")
        XCTAssertTrue(UITestDriver.reveal(price, in: app), app.debugDescription)
        UITestDriver.typeDigits(price, "4", in: app)
        let place = UITestDriver.field(app, "qa.diesel.location")
        XCTAssertTrue(UITestDriver.reveal(place, in: app), app.debugDescription)
        place.tap()
        place.typeText("QASTOP")
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QASTOP"), app.debugDescription)
        XCTAssertTrue(UITestDriver.waitForText(app, "40"), app.debugDescription)

        UITestDriver.tapRow(app, "qa.diesel.row")
        let edited = UITestDriver.field(app, "qa.diesel.volume")
        XCTAssertTrue(edited.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.replaceText(edited, "20", in: app)
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "20.0 gal"), app.debugDescription)

        let scope = UITestDriver.any(app, "qa.diesel.scope")
        if scope.exists { scope.tap() }
        UITestDriver.swipeDelete(app, "qa.diesel.row")
        XCTAssertFalse(UITestDriver.waitForText(app, "QASTOP", timeout: 2))
    }

    func testExpenseCreateEditAndDeleteUpdatesTheTotal() {
        let app = UITestDriver.launch(self)
        UITestDriver.openTool(app, "qa.tool.expenses", titles: ["Other expenses", "Разные расходы"])
        UITestDriver.tap(app, "qa.expense.add")
        let amount = UITestDriver.field(app, "qa.expense.amount")
        XCTAssertTrue(amount.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.typeDigits(amount, "15", in: app)
        let note = UITestDriver.field(app, "qa.expense.description")
        XCTAssertTrue(UITestDriver.reveal(note, in: app), app.debugDescription)
        note.tap()
        note.typeText("QATOLL")
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QATOLL"), app.debugDescription)
        let total = UITestDriver.any(app, "qa.expense.total")
        XCTAssertTrue(total.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(total.label.contains("15"), total.label)

        UITestDriver.tapRow(app, "qa.expense.row")
        let edited = UITestDriver.field(app, "qa.expense.amount")
        XCTAssertTrue(edited.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.replaceText(edited, "40", in: app)
        UITestDriver.save(app)
        XCTAssertTrue(total.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(total.label.contains("40"), total.label)

        UITestDriver.swipeDelete(app, "qa.expense.row")
        let confirm = app.buttons["Delete"].firstMatch
        if confirm.waitForExistence(timeout: 3) {
            confirm.tap()
        }
        XCTAssertFalse(UITestDriver.waitForText(app, "QATOLL", timeout: 2))
    }

    func testMaintenanceReminderAndVisitRoundTrip() {
        let app = UITestDriver.launch(self)
        UITestDriver.openTool(app, "qa.tool.maintenance", titles: ["Maintenance", "ТО"])
        UITestDriver.tap(app, "qa.maintenance.add")
        let title = UITestDriver.field(app, "qa.maintenance.title")
        XCTAssertTrue(title.waitForExistence(timeout: 6), app.debugDescription)
        title.tap()
        title.typeText("QAOIL")
        let interval = UITestDriver.field(app, "qa.maintenance.interval")
        if interval.waitForExistence(timeout: 2) {
            UITestDriver.typeDigits(interval, "15000", in: app)
        }
        let odometer = UITestDriver.field(app, "qa.maintenance.odometer")
        if odometer.exists {
            UITestDriver.typeDigits(odometer, "1000", in: app)
        }
        let byDate = app.buttons["By date"].firstMatch
        if byDate.waitForExistence(timeout: 2) {
            byDate.tap()
        }
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QAOIL"), app.debugDescription)
        UITestDriver.tap(app, "qa.maintenance.delete")
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4), app.debugDescription)
        confirm.tap()
        XCTAssertFalse(UITestDriver.waitForText(app, "QAOIL", timeout: 2))

        UITestDriver.tap(app, "qa.maintenance.archiveAdd")
        let shop = UITestDriver.field(app, "qa.maintenance.shop")
        XCTAssertTrue(shop.waitForExistence(timeout: 6), app.debugDescription)
        shop.tap()
        shop.typeText("QASHOP")
        let line = UITestDriver.field(app, "qa.maintenance.line")
        XCTAssertTrue(UITestDriver.reveal(line, in: app), app.debugDescription)
        line.tap()
        line.typeText("QAJOB")
        let price = UITestDriver.field(app, "qa.maintenance.price")
        XCTAssertTrue(UITestDriver.reveal(price, in: app), app.debugDescription)
        UITestDriver.typeDigits(price, "80", in: app)
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QASHOP"), app.debugDescription)
        XCTAssertTrue(UITestDriver.waitForText(app, "80"), app.debugDescription)
        UITestDriver.tap(app, "qa.maintenance.visitDelete")
        let confirmVisit = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirmVisit.waitForExistence(timeout: 4), app.debugDescription)
        confirmVisit.tap()
        XCTAssertFalse(UITestDriver.waitForText(app, "QASHOP", timeout: 2))
    }

    func testTaxDayUpdatesThePerDiemTotal() {
        let app = UITestDriver.launch(self)
        ensurePremium(app)
        UITestDriver.openTool(app, "qa.tool.tax", titles: ["Taxes", "Налоги"])
        let day = UITestDriver.any(app, "qa.tax.day.1")
        XCTAssertTrue(UITestDriver.reveal(day, in: app), app.debugDescription)
        day.tap()
        XCTAssertTrue(UITestDriver.waitForText(app, "Per diem (1"), app.debugDescription)
        day.tap()
        XCTAssertTrue(UITestDriver.waitForText(app, "Per diem (0"), app.debugDescription)
        UITestDriver.openTool(app, "qa.tool.map", titles: ["Map", "Rate map", "Карта"])
        let monthChip = UITestDriver.any(app, "qa.map.month")
        if monthChip.waitForExistence(timeout: 4) {
            monthChip.tap()
            UITestDriver.tap(app, "qa.map.year")
            UITestDriver.tap(app, "qa.map.week")
        }
    }

    private func ensurePremium(_ app: XCUIApplication) {
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 12), app.debugDescription)
        profile.tap()
        let inactive = UITestDriver.any(app, "profile.premium.inactive")
        let active = UITestDriver.any(app, "profile.premium.active")
        let row = NSPredicate { _, _ in inactive.exists || active.exists }
        let expectation = XCTNSPredicateExpectation(predicate: row, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 12), .completed)
        guard inactive.exists else { return }
        inactive.tap()
        UITestDriver.tap(app, "paywall.plan.monthly")
        UITestDriver.tap(app, "paywall.plan.annual")
        UITestDriver.tap(app, "paywall.restore")
        let ok = app.buttons["OK"]
        if ok.waitForExistence(timeout: 3) { ok.tap() }
        UITestDriver.tap(app, "paywall.subscribe")
        XCTAssertTrue(active.waitForExistence(timeout: 25), app.debugDescription)
    }
}
