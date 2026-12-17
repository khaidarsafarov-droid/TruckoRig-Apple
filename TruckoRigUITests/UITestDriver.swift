import XCTest

enum UITestDriver {
    /// Add Load asks before saving a load without addresses or miles (GB-138 1.5).
    static func confirmIncompleteLoadIfAsked(_ app: XCUIApplication) {
        let anyway = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["Save anyway", "Всё равно сохранить"])
        ).firstMatch
        if anyway.waitForExistence(timeout: 4) { anyway.tap() }
    }
    static func launch(_ test: XCTestCase, onboarding: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunch.argument, "YES"]
        if onboarding {
            app.launchArguments.append(UITestLaunch.onboardingArgument)
        }
        app.launchEnvironment = [UITestLaunch.environmentKey: "1"]
        test.addUIInterruptionMonitor(withDescription: "System alert") { alert in
            let deny = alert.buttons["Don’t Allow"]
            if deny.exists {
                deny.tap()
                return true
            }
            let allow = alert.buttons["Allow"]
            if allow.exists {
                allow.tap()
                return true
            }
            return false
        }
        app.launch()
        return app
    }

    static func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    static func field(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.textFields.matching(identifier: identifier).firstMatch
    }

    static func tap(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: identifier).firstMatch
        let fallback = any(app, identifier)
        let present = button.exists ? button : fallback
        XCTAssertTrue(
            reveal(present, in: app),
            "Missing \(identifier)\n\(app.debugDescription)",
            file: file,
            line: line
        )
        let target = button.exists ? button : fallback
        press(app, target)
    }

    /// Hits the visible top of the control. `element.tap()` refuses controls the simulator
    /// marks as not hittable, including toolbar buttons and chips that are on screen.
    static func press(_ app: XCUIApplication, _ element: XCUIElement) {
        let frame = element.frame
        guard frame.width > 1, frame.height > 1 else {
            element.tap()
            return
        }
        let y = frame.height > 80 ? frame.minY + 72 : frame.minY + frame.height / 2
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: y))
            .tap()
    }

    static func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 6) { return true }
        for _ in 0..<5 {
            app.swipeUp()
            if element.waitForExistence(timeout: 1) { return true }
        }
        for _ in 0..<6 {
            app.swipeDown()
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }

    static func openTool(_ app: XCUIApplication, _ id: String, titles: [String]) {
        let journal = app.tabBars.buttons["Journal"]
        if journal.exists { journal.tap() }
        let menu = any(app, "journalToolsMenu")
        XCTAssertTrue(reveal(menu, in: app), app.debugDescription)
        menu.tap()
        let labeled = app.buttons[titles[0]].firstMatch
        if labeled.waitForExistence(timeout: 2) {
            labeled.tap()
        } else {
            let item = any(app, id)
            XCTAssertTrue(item.waitForExistence(timeout: 3), app.debugDescription)
            item.tap()
        }
        if waitForTitles(app, titles) { return }
        if menu.exists { menu.tap() }
        let again = app.buttons[titles[0]].firstMatch
        if again.waitForExistence(timeout: 3) {
            again.tap()
        }
        XCTAssertTrue(waitForTitles(app, titles), app.debugDescription)
    }

    private static func waitForTitles(_ app: XCUIApplication, _ titles: [String]) -> Bool {
        let appeared = NSPredicate { _, _ in
            titles.contains { app.navigationBars[$0].exists || app.staticTexts[$0].exists }
        }
        let expectation = XCTNSPredicateExpectation(predicate: appeared, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: 6) == .completed
    }

    static func typeDigits(_ field: XCUIElement, _ digits: String, in app: XCUIApplication) {
        focus(field, in: app)
        guard field.isHittable else { return }
        field.typeText(digits)
        let value = (field.value as? String) ?? ""
        if value.filter(\.isNumber).contains(digits) { return }
        for character in digits {
            let key = app.keys[String(character)].firstMatch
            if key.waitForExistence(timeout: 2) {
                key.tap()
            }
        }
    }

    static func replaceText(_ field: XCUIElement, _ text: String, in app: XCUIApplication) {
        focus(field, in: app)
        guard field.isHittable else { return }
        field.press(forDuration: 1.1)
        let selectAll = app.menuItems["Select All"].firstMatch
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
        }
        field.typeText(text)
    }

    static func save(_ app: XCUIApplication) {
        let button = app.buttons.matching(identifier: "qa.form.save").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), app.debugDescription)
        let enabled = NSPredicate(format: "isEnabled == true")
        let expectation = XCTNSPredicateExpectation(predicate: enabled, object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 8), .completed, app.debugDescription)
        if button.isHittable {
            button.tap()
        } else {
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    /// List-row buttons ignore a normal accessibility tap. A coordinate on the visible row does not.
    static func tapRow(
        _ app: XCUIApplication,
        _ identifier: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = app.buttons.matching(identifier: identifier).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), app.debugDescription, file: file, line: line)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private static func focus(_ field: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            let done = app.buttons["Done"].firstMatch
            if !field.isHittable, done.exists, done.isHittable {
                done.tap()
            }
            if field.isHittable {
                field.tap()
                return
            }
            app.swipeUp()
        }
        if field.exists {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    static func contains(_ app: XCUIApplication, _ text: String) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text))
            .firstMatch
            .exists
    }

    static func waitForText(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 8) -> Bool {
        let match = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text))
            .firstMatch
        return match.waitForExistence(timeout: timeout)
    }

    static func swipeDelete(_ app: XCUIApplication, _ identifier: String) {
        let row = any(app, identifier)
        XCTAssertTrue(row.waitForExistence(timeout: 6), app.debugDescription)
        row.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 4), app.debugDescription)
        delete.tap()
    }
}
