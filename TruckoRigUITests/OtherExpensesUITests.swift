import XCTest

/// Other expenses: a deleted row comes back with Undo, and CSV export opens the paywall for a
/// free user (UI-test launches never have Premium).
final class OtherExpensesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeleteThenUndoKeepsTheRowAndCsvIsBehindPremium() {
        let app = XCUIApplication()
        app.launchArguments = [Launch.argument, "YES"]
        app.launchEnvironment = [Launch.environmentKey: "1"]
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
            for title in ["Don’t Allow", "Allow", "OK"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
        app.launch()

        openOtherExpenses(app)

        // Add a $12.34 scale ticket. The simulator keeps data between attempts, so count rows.
        let add = app.buttons["expensesAdd"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        let rows = app.buttons.matching(identifier: "expenseRow")
        let before = rows.count
        add.tap()
        let amount = app.textFields["expenseEditorAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 8), app.debugDescription)
        amount.tap()
        amount.typeText("12.34")
        let scales = app.buttons["expenseCategory_scales"]
        if scales.waitForExistence(timeout: 3) { scales.tap() }
        let save = app.buttons["expenseEditorSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 4), app.debugDescription)
        save.tap()

        let row = rows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitForCount(rows, before + 1), app.debugDescription)

        // Swipe-delete, confirm, then Undo inside the 6 s window.
        row.swipeLeft()
        let swipeDelete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(swipeDelete.waitForExistence(timeout: 4), app.debugDescription)
        swipeDelete.tap()
        let confirm = confirmButton(app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 4), app.debugDescription)
        confirm.tap()

        let undo = app.buttons["expensesUndo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4), app.debugDescription)
        undo.tap()
        XCTAssertTrue(waitForCount(rows, before + 1), "Row missing after Undo.\n\(app.debugDescription)")

        // CSV is Premium: a free user gets the paywall, not a share sheet.
        let share = app.buttons["expensesShare"]
        XCTAssertTrue(share.waitForExistence(timeout: 6), app.debugDescription)
        share.tap()
        let csv = csvButton(app)
        XCTAssertTrue(csv.waitForExistence(timeout: 4), app.debugDescription)
        csv.tap()
        let paywall = app.descendants(matching: .any)["paywall.subscribe"]
        XCTAssertTrue(paywall.waitForExistence(timeout: 10), app.debugDescription)
    }

    private func waitForCount(_ query: XCUIElementQuery, _ expected: Int) -> Bool {
        let predicate = NSPredicate(format: "count == %d", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: query)
        return XCTWaiter.wait(for: [expectation], timeout: 8) == .completed
    }

    private func openOtherExpenses(_ app: XCUIApplication) {
        let menu = app.buttons["journalToolsMenu"]
        if menu.waitForExistence(timeout: 20) {
            menu.tap()
            let item = app.buttons["Other expenses"]
            XCTAssertTrue(item.waitForExistence(timeout: 6), app.debugDescription)
            item.tap()
            return
        }
        // iPad sidebar.
        let sidebar = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Other expenses"))
            .firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 8), app.debugDescription)
        sidebar.tap()
    }

    /// The confirmation dialog's Delete (an action sheet on iPhone, a popover or alert on iPad).
    private func confirmButton(_ app: XCUIApplication) -> XCUIElement {
        let sheet = app.sheets.buttons["Delete"]
        if sheet.waitForExistence(timeout: 2) { return sheet }
        let alert = app.alerts.buttons["Delete"]
        if alert.exists { return alert }
        let all = app.buttons.matching(identifier: "Delete")
        return all.element(boundBy: max(0, all.count - 1))
    }

    private func csvButton(_ app: XCUIApplication) -> XCUIElement {
        let identified = app.buttons["expensesShareCsv"]
        if identified.waitForExistence(timeout: 2) { return identified }
        return app.buttons["Spreadsheet (CSV)"]
    }

    /// The UI test bundle cannot import the app target, so the launch contract is duplicated here.
    private enum Launch {
        static let argument = "-TruckoRigUITest"
        static let environmentKey = "TRUCKORIG_UI_TEST"
    }
}
