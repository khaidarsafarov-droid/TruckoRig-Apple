import XCTest

/// Diesel and tax. Each one is saved, checked, edited or removed, and the total on the screen
/// has to move. Paychecks, other expenses and maintenance were redesigned; their flows are
/// covered by their own screen tests.
final class FinanceFormsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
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

    func testTaxDayUpdatesThePerDiemTotal() {
        let app = UITestDriver.launch(self)
        ensurePremium(app)
        UITestDriver.openTool(app, "qa.tool.tax", titles: ["Taxes", "Налоги"])
        // The per-diem calendar lives in a sheet behind "Edit days"; the total stays on the screen.
        let edit = UITestDriver.any(app, "taxEditPerDiem")
        XCTAssertTrue(UITestDriver.reveal(edit, in: app), app.debugDescription)
        toggleFirstOfMonth(app, edit: edit)
        XCTAssertTrue(UITestDriver.waitForText(app, "Per diem (1"), app.debugDescription)
        toggleFirstOfMonth(app, edit: edit)
        XCTAssertTrue(UITestDriver.waitForText(app, "Per diem (0"), app.debugDescription)
        UITestDriver.openTool(app, "qa.tool.map", titles: ["Map", "Rate map", "Карта"])
        let monthChip = UITestDriver.any(app, "qa.map.month")
        if monthChip.waitForExistence(timeout: 4) {
            monthChip.tap()
            UITestDriver.tap(app, "qa.map.ytd")
            UITestDriver.tap(app, "qa.map.week")
        }
    }

    /// Opens the per-diem sheet, taps day 1, and closes the sheet.
    private func toggleFirstOfMonth(_ app: XCUIApplication, edit: XCUIElement) {
        edit.tap()
        let day = UITestDriver.any(app, "qa.tax.day.1")
        XCTAssertTrue(UITestDriver.reveal(day, in: app), app.debugDescription)
        day.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 6), app.debugDescription)
        done.tap()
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
