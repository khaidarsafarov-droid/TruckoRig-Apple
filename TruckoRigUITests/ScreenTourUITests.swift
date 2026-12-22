import XCTest

/// Opens each primary screen and taps the controls that can finish on the simulator.
///
/// Billing uses the StoreKit test file. Location and the photo library are stubbed while
/// `UITestLaunch` is set, so this does not ask for GPS, the camera, or the system picker.
/// Destructive actions (delete everything, iCloud delete) and the system share sheet are left
/// for the manual checklist.
final class ScreenTourUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPrimaryScreensAndControls() {
        // On failure, keep a screenshot and the view hierarchy so CI artifacts show what was on screen.
        addTeardownBlock { [weak self] in
            guard let self, (self.testRun?.failureCount ?? 0) > 0 else { return }
            let app = XCUIApplication()
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "screen-tour-failure"
            shot.lifetime = .keepAlways
            self.add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "screen-tour-hierarchy"
            tree.lifetime = .keepAlways
            self.add(tree)
        }
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunch.argument, "YES"]
        app.launchEnvironment = [UITestLaunch.environmentKey: "1"]
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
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

        let journal = tab(app, "qa.tab.journal", ["Journal", "Журнал", "Diario"])
        XCTAssertTrue(journal.waitForExistence(timeout: 20), app.debugDescription)
        journal.tap()

        tap(app, "qa.filter.all")
        tap(app, "qa.filter.today")
        tap(app, "qa.filter.week")
        tap(app, "qa.filter.lastWeek")
        tap(app, "qa.filter.month")
        tap(app, "qa.filter.all")
        tap(app, "qa.filter.disputes")
        tap(app, "qa.filter.week")
        app.swipeDown()

        tap(app, "qa.journal.search")
        let search = UITestDriver.field(app, "qa.journal.query")
        if search.waitForExistence(timeout: 4) {
            for _ in 0..<3 where !search.isHittable {
                app.swipeUp()
            }
            if search.isHittable {
                search.tap()
                search.typeText("qa")
                let done = app.keyboards.buttons["Search"].firstMatch
                if done.waitForExistence(timeout: 2) { done.tap() }
            }
            let cancelSearch = button(app, "Cancel", "Отмена", "Cancelar", "Annuler")
            if cancelSearch.exists, cancelSearch.isHittable { cancelSearch.tap() }
        }
        if UITestDriver.field(app, "qa.journal.query").exists {
            let searchButton = any(app, "qa.journal.search")
            if searchButton.isHittable {
                searchButton.tap()
            } else if searchButton.exists {
                searchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }

        tap(app, "journalCalendar")
        let closeCalendar = any(app, "qa.calendar.close")
        if closeCalendar.waitForExistence(timeout: 4) {
            let selectWeek = any(app, "qa.calendar.week")
            if selectWeek.exists, selectWeek.isHittable {
                selectWeek.tap()
            } else if closeCalendar.isHittable {
                closeCalendar.tap()
            }
        }


        tap(app, "journal.share")
        // iOS 26 shows this confirmation dialog as a popover without a hittable Cancel.
        // Wait for one of its options, then close it by tapping outside the popover.
        let shareOption = app.buttons["Plain text"].firstMatch
        _ = shareOption.waitForExistence(timeout: 4)
        let toolsMenu = any(app, "journalToolsMenu")
        let outside = [CGVector(dx: 0.5, dy: 0.92), CGVector(dx: 0.1, dy: 0.6), CGVector(dx: 0.9, dy: 0.6)]
        for spot in outside where shareOption.exists || (toolsMenu.exists && !toolsMenu.isHittable) {
            app.coordinate(withNormalizedOffset: spot).tap()
            _ = toolsMenu.waitForExistence(timeout: 1)
        }
        if shareOption.exists {
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists, cancel.isHittable { cancel.tap() }
        }

        let tools = [
            ("qa.tool.analytics", ["My numbers", "Мои цифры"]),
            ("qa.tool.paycheck", ["Paychecks", "Зарплата"]),
            ("qa.tool.diesel", ["Diesel", "Дизель"]),
            ("qa.tool.expenses", ["Other expenses", "Разные расходы"]),
            ("qa.tool.tax", ["Taxes", "Налоги"]),
            ("qa.tool.maintenance", ["Maintenance", "ТО"]),
            ("qa.tool.gallery", ["Gallery", "Галерея"]),
            ("qa.tool.map", ["Map", "Rate map", "Карта"])
        ]
        for tool in tools {
            UITestDriver.openTool(app, tool.0, titles: tool.1)
            let back = app.navigationBars.buttons["Journal"].firstMatch
            if back.waitForExistence(timeout: 2), back.isHittable {
                back.tap()
            }
        }

        app.tabBars.buttons["Journal"].tap()
        let add = any(app, "journal.addLoad")
        XCTAssertTrue(add.waitForExistence(timeout: 6), app.debugDescription)
        add.tap()
        XCTAssertTrue(UITestDriver.field(app, "addLoad.tripId").waitForExistence(timeout: 8), app.debugDescription)
        let dismiss = button(app, "Cancel", "Отмена", "Cancelar", "Annuler")
        if dismiss.waitForExistence(timeout: 3) {
            dismiss.tap()
        }

        tab(app, "qa.tab.goal", ["Stats", "Статистика", "Estadísticas", "Statistiques"]).tap()
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 8), app.debugDescription)

        tab(app, "qa.tab.profile", ["Profile", "Профиль", "Perfil", "Profil"]).tap()
        let edit = button(app, "Edit", "Изменить", "Editar", "Modifier")
        if edit.waitForExistence(timeout: 6) {
            edit.tap()
            let dismissEdit = button(app, "Cancel", "Отмена", "Cancelar", "Annuler")
            XCTAssertTrue(dismissEdit.waitForExistence(timeout: 6), app.debugDescription)
            dismissEdit.tap()
        }

        let inactive = any(app, "profile.premium.inactive")
        let active = any(app, "profile.premium.active")
        let premiumRow = NSPredicate { _, _ in inactive.exists || active.exists }
        wait(for: [XCTNSPredicateExpectation(predicate: premiumRow, object: nil)], timeout: 12)
        if inactive.exists {
            inactive.tap()
            let closePaywall = any(app, "qa.paywall.close")
            XCTAssertTrue(closePaywall.waitForExistence(timeout: 8), app.debugDescription)
            closePaywall.tap()
        }

        // Settings is the last item of the journal menu (moved from Profile).
        tab(app, "qa.tab.journal", ["Journal", "Журнал"]).tap()
        let menu = any(app, "journalToolsMenu")
        XCTAssertTrue(reveal(menu, in: app), app.debugDescription)
        menu.tap()
        let settings = any(app, "qa.open.settings")
        XCTAssertTrue(settings.waitForExistence(timeout: 6), app.debugDescription)
        settings.tap()
        let light = button(app, "Light", "Светлая", "Claro", "Claire")
        if light.waitForExistence(timeout: 6) {
            light.tap()
        }

        openSettingsPage(app, id: "qa.settings.privacy", titles: ["Privacy", "Приватность"])
        openSettingsPage(app, id: "qa.settings.about", titles: ["About", "О приложении"])
        openSettingsPage(
            app,
            id: "qa.settings.feedback",
            titles: ["Send feedback", "Отправить отзыв", "What to improve", "Что улучшить"]
        )
    }

    private func openTool(_ app: XCUIApplication, id: String, titles: [String]) {
        let menu = any(app, "journalToolsMenu")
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
        XCTAssertTrue(waitForTitle(app, titles), app.debugDescription)
        goBack(app)
    }

    private func openSettingsPage(_ app: XCUIApplication, id: String, titles: [String]) {
        let link = any(app, id)
        XCTAssertTrue(reveal(link, in: app), app.debugDescription)
        link.tap()
        XCTAssertTrue(waitForTitle(app, titles), app.debugDescription)
        goBack(app)
    }

    private func waitForTitle(_ app: XCUIApplication, _ titles: [String]) -> Bool {
        let appeared = NSPredicate { _, _ in
            for title in titles {
                if app.navigationBars[title].exists { return true }
                if app.staticTexts[title].exists { return true }
            }
            return false
        }
        let expectation = XCTNSPredicateExpectation(predicate: appeared, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: 8) == .completed
    }

    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.firstMatch
        if back.exists, back.isHittable {
            back.tap()
            return
        }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let element = any(app, identifier)
        XCTAssertTrue(reveal(element, in: app), "Missing \(identifier)\n\(app.debugDescription)")
        for _ in 0..<4 where !element.isHittable {
            app.swipeUp()
        }
        if element.isHittable {
            element.tap()
            return
        }
        UITestDriver.press(app, element)
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tab(_ app: XCUIApplication, _ identifier: String, _ labels: [String]) -> XCUIElement {
        let bar = app.tabBars.firstMatch
        let identified = bar.buttons[identifier]
        if identified.exists { return identified }
        for label in labels {
            let match = bar.buttons[label]
            if match.exists { return match }
        }
        let anywhere = app.descendants(matching: .any)[identifier]
        if anywhere.exists { return anywhere }
        return bar.buttons[labels[0]]
    }

    private func button(_ app: XCUIApplication, _ labels: String...) -> XCUIElement {
        for label in labels {
            let match = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if match.exists { return match }
        }
        return app.buttons[labels[0]].firstMatch
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 4) { return true }
        for _ in 0..<4 {
            app.swipeUp()
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }
}
