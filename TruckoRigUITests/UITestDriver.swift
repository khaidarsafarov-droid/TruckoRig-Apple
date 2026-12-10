import XCTest

enum UITestDriver {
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
        let typed = app.textFields.matching(identifier: identifier).firstMatch
        if typed.exists { return typed }
        return any(app, identifier)
    }

    static func tap(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = any(app, identifier)
        XCTAssertTrue(
            reveal(element, in: app),
            "Missing \(identifier)\n\(app.debugDescription)",
            file: file,
            line: line
        )
        if element.isHittable {
            element.tap()
            return
        }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    static func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 6) { return true }
        for _ in 0..<5 {
            app.swipeUp()
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }

    static func openTool(_ app: XCUIApplication, _ id: String, titles: [String]) {
        let journal = app.tabBars.buttons["Journal"]
        if journal.exists { journal.tap() }
        let menu = any(app, "uitest.menu")
        XCTAssertTrue(reveal(menu, in: app), app.debugDescription)
        menu.tap()
        let item = any(app, id)
        if item.waitForExistence(timeout: 2) {
            item.tap()
        } else {
            let labeled = app.buttons[titles[0]]
            XCTAssertTrue(labeled.waitForExistence(timeout: 3), app.debugDescription)
            labeled.tap()
        }
        let appeared = NSPredicate { _, _ in
            titles.contains { app.navigationBars[$0].exists || app.staticTexts[$0].exists }
        }
        let expectation = XCTNSPredicateExpectation(predicate: appeared, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 8), .completed, app.debugDescription)
    }

    static func typeDigits(_ field: XCUIElement, _ digits: String, in app: XCUIApplication) {
        focus(field)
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
        focus(field)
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

    private static func focus(_ field: XCUIElement) {
        if field.isHittable {
            field.tap()
            return
        }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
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
