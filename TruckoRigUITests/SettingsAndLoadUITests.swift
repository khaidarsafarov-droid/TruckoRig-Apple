import XCTest

/// Settings, the weekly goal, profile, onboarding, a load's chips, and delete-all.
final class SettingsAndLoadUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testGoalProfileAndSettingsControls() {
        let app = UITestDriver.launch(self)
        let goal = app.tabBars.buttons["Stats"]
        XCTAssertTrue(goal.waitForExistence(timeout: 15), app.debugDescription)
        goal.tap()
        UITestDriver.tap(app, "qa.goal.edit")
        let amount = UITestDriver.field(app, "qa.goal.amount")
        XCTAssertTrue(amount.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.replaceText(amount, "8000", in: app)
        let nudges = app.switches.firstMatch
        if nudges.exists { nudges.tap() }
        UITestDriver.save(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "8,000") || UITestDriver.waitForText(app, "8000"))

        app.tabBars.buttons["Profile"].tap()
        let inactive = UITestDriver.any(app, "profile.premium.inactive")
        if inactive.waitForExistence(timeout: 6) {
            inactive.tap()
            let subscribe = UITestDriver.any(app, "paywall.subscribe")
            if subscribe.waitForExistence(timeout: 8) {
                UITestDriver.press(app, subscribe)
            }
            _ = UITestDriver.any(app, "profile.premium.active").waitForExistence(timeout: 12)
        }
        // GB-138 4.13: the Backup row opens Data & backups directly.
        let backup = UITestDriver.any(app, "qa.profile.backup")
        XCTAssertTrue(backup.waitForExistence(timeout: 8), app.debugDescription)
        backup.tap()
        XCTAssertTrue(app.navigationBars["Backup & sync"].waitForExistence(timeout: 8), app.debugDescription)
        let backToProfile = app.navigationBars.buttons["BackButton"].firstMatch
        XCTAssertTrue(backToProfile.waitForExistence(timeout: 4), app.debugDescription)
        backToProfile.tap()
        // Settings is the last item of the journal menu (moved from Profile).
        app.tabBars.buttons["Journal"].tap()
        let menu = UITestDriver.any(app, "journalToolsMenu")
        XCTAssertTrue(UITestDriver.reveal(menu, in: app), app.debugDescription)
        menu.tap()
        let settingsRow = UITestDriver.any(app, "qa.open.settings")
        XCTAssertTrue(settingsRow.waitForExistence(timeout: 6), app.debugDescription)
        settingsRow.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8), app.debugDescription)
        // Settings is a hub; each group opens its own page.
        openPage(app, "qa.settings.page.appearance")
        UITestDriver.tap(app, "qa.theme.dark")
        UITestDriver.tap(app, "qa.theme.light")
        UITestDriver.tap(app, "qa.theme.system")
        toggle(app, "qa.settings.motion")
        toggle(app, "qa.settings.sound")
        toggle(app, "qa.settings.vibration")
        // Scrolling down to the week pickers can leave "Widget settings" above the navigation bar;
        // reveal() counts an off-screen row as found, so bring it back into the visible band first.
        scrollRowIntoVisibleBand(UITestDriver.any(app, "qa.settings.widget"), in: app)
        UITestDriver.tap(app, "qa.settings.widget")
        let gross = app.switches.firstMatch
        if gross.waitForExistence(timeout: 4) { gross.tap() }
        UITestDriver.save(app)
        backToSettings(app)

        openPage(app, "qa.settings.page.language")
        UITestDriver.tap(app, "qa.units.kilometers")
        UITestDriver.tap(app, "qa.units.miles")
        openPicker(app, "qa.settings.language", label: "Language")
        closePickerMenu(app)
        backToSettings(app)

        openPage(app, "qa.settings.page.weeks")
        openPicker(app, "qa.settings.weekStart", label: "Week starts on")
        choose(app, "Sunday")
        confirmWeekChange(app)
        openPicker(app, "qa.settings.dieselWeek", label: "Diesel week starts")
        choose(app, "Monday")
        confirmWeekChange(app)
        backToSettings(app)

        openPage(app, "qa.settings.page.rpm")
        let rpm = UITestDriver.field(app, "qa.settings.rpmMin")
        if UITestDriver.reveal(rpm, in: app) {
            UITestDriver.typeDigits(rpm, "2", in: app)
        }
        backToSettings(app)

        openPage(app, "qa.settings.page.notifications")
        toggle(app, "qa.settings.notifyMissing")
        toggle(app, "qa.settings.notifyMaintenance")
        toggle(app, "qa.settings.quiet")
        backToSettings(app)

        openPage(app, "qa.settings.page.telegram")
        let addBot = app.buttons.matching(identifier: "qa.telegram.add").firstMatch
        XCTAssertTrue(UITestDriver.reveal(addBot, in: app), app.debugDescription)
        if addBot.exists, !addBot.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(addBot.waitForExistence(timeout: 4), app.debugDescription)
        if addBot.isHittable {
            addBot.tap()
        } else {
            UITestDriver.press(app, addBot)
        }
        let cancel = app.buttons.matching(identifier: "qa.telegram.cancel").firstMatch
        let tokenSheet = app.navigationBars["Telegram bot token"]
        XCTAssertTrue(
            cancel.waitForExistence(timeout: 8) || tokenSheet.waitForExistence(timeout: 2),
            app.debugDescription
        )
        if cancel.exists, cancel.isHittable {
            cancel.tap()
        }

        // Settings is pushed from the journal menu now, so leaving it lands on the
        // Journal, not Profile. Pop back to the Journal root, then open the Profile tab.
        for _ in 0..<4 {
            let back = app.navigationBars.buttons["BackButton"].firstMatch
            if back.exists, back.isHittable { back.tap() } else { break }
        }
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 6), app.debugDescription)
        profileTab.tap()
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6), app.debugDescription)
        edit.tap()
        let given = UITestDriver.field(app, "qa.profile.given")
        XCTAssertTrue(given.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.replaceText(given, "QA", in: app)
        let family = UITestDriver.field(app, "qa.profile.family")
        if family.exists {
            family.tap()
            family.typeText("DRIVER")
        }
        UITestDriver.tap(app, "qa.profile.save")
        XCTAssertTrue(UITestDriver.waitForText(app, "QA") || app.navigationBars["Edit profile"].exists)
    }

    func testLoadChipsOpenAndTheLoadCanBeDeleted() {
        let app = UITestDriver.launch(self)
        let add = UITestDriver.any(app, "journal.addLoad")
        XCTAssertTrue(add.waitForExistence(timeout: 15), app.debugDescription)
        add.tap()
        let trip = UITestDriver.field(app, "addLoad.tripId")
        XCTAssertTrue(trip.waitForExistence(timeout: 8), app.debugDescription)
        trip.tap()
        trip.typeText("QADETAIL")
        UITestDriver.typeDigits(UITestDriver.field(app, "addLoad.rate"), "900", in: app)
        UITestDriver.typeDigits(UITestDriver.field(app, "addLoad.miles"), "300", in: app)
        let save = app.buttons["addLoad.save"].firstMatch
        let enabled = NSPredicate(format: "isEnabled == true")
        let ready = XCTNSPredicateExpectation(predicate: enabled, object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 8), .completed, app.debugDescription)
        save.tap()
        UITestDriver.confirmIncompleteLoadIfAsked(app)
        XCTAssertTrue(UITestDriver.waitForText(app, "QADETAIL"), app.debugDescription)

        let camera = UITestDriver.any(app, "qa.load.camera")
        if camera.waitForExistence(timeout: 3) {
            UITestDriver.press(app, camera)
            if app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 3) {
                app.buttons["Cancel"].firstMatch.tap()
            } else if app.navigationBars["Take a photo"].exists {
                let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
                top.press(forDuration: 0.05, thenDragTo: bottom)
                let close = app.navigationBars["Take a photo"].buttons.firstMatch
                if close.exists { UITestDriver.press(app, close) }
            }
        }

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "QADETAIL")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), app.debugDescription)
        UITestDriver.press(app, row)

        // GB-138 2.6: the first Delivered tap marks the load at once; the second opens the time editor.
        UITestDriver.tap(app, "uitest.chip.finish")
        XCTAssertTrue(UITestDriver.any(app, "qa.load.notice").waitForExistence(timeout: 6), app.debugDescription)
        for chip in ["uitest.chip.miles", "uitest.chip.deadhead", "uitest.chip.finish", "uitest.chip.dispute"] {
            UITestDriver.tap(app, chip)
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 6), app.debugDescription)
            cancel.tap()
        }

        UITestDriver.tap(app, "qa.load.more")
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 4), app.debugDescription)
        delete.tap()
        let confirm = app.buttons["Delete"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        XCTAssertFalse(UITestDriver.waitForText(app, "QADETAIL", timeout: 3))
    }

    func testOnboardingContinueAndSkip() {
        let skipped = UITestDriver.launch(self, onboarding: true)
        let skip = skipped.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 12), skipped.debugDescription)
        skip.tap()
        XCTAssertTrue(UITestDriver.any(skipped, "journal.addLoad").waitForExistence(timeout: 8))

        let app = UITestDriver.launch(self, onboarding: true)
        let given = UITestDriver.field(app, "qa.onboard.given")
        XCTAssertTrue(given.waitForExistence(timeout: 8), app.debugDescription)
        given.tap()
        given.typeText("Sam")
        let family = UITestDriver.field(app, "qa.onboard.family")
        family.tap()
        family.typeText("Haul")
        app.buttons["Continue"].tap()
        let later = app.buttons["Later"]
        XCTAssertTrue(later.waitForExistence(timeout: 8), app.debugDescription)
        later.tap()
        XCTAssertTrue(UITestDriver.any(app, "journal.addLoad").waitForExistence(timeout: 8))
    }

    private func toggle(_ app: XCUIApplication, _ identifier: String) {
        let control = UITestDriver.any(app, identifier)
        XCTAssertTrue(UITestDriver.reveal(control, in: app), app.debugDescription)
        control.tap()
    }

    private func openPicker(_ app: XCUIApplication, _ identifier: String, label: String) {
        let control = UITestDriver.any(app, identifier)
        if control.waitForExistence(timeout: 2) {
            pressPickerRow(control, in: app)
            return
        }
        let row = app.staticTexts[label].firstMatch
        XCTAssertTrue(UITestDriver.reveal(row, in: app), app.debugDescription)
        UITestDriver.press(app, row)
    }

    /// Changing a week start asks first (GB-138 4.4).
    private func confirmWeekChange(_ app: XCUIApplication) {
        let apply = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["Recalculate weeks", "Пересчитать недели"])
        ).firstMatch
        if apply.waitForExistence(timeout: 3) { apply.tap() }
    }

    private func choose(_ app: XCUIApplication, _ label: String) {
        let option = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
        if option.waitForExistence(timeout: 3) {
            if option.isHittable {
                option.tap()
            } else {
                option.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }
    }

    private func openPage(_ app: XCUIApplication, _ identifier: String) {
        backToSettings(app)
        let link = UITestDriver.any(app, identifier)
        XCTAssertTrue(UITestDriver.reveal(link, in: app), app.debugDescription)
        link.tap()
    }

    /// Opens a Settings picker with a real tap on its row. The P0 backup status row pushes
    /// "Week starts on" down until its centre (y = 850.5) is behind the tab bar (buttons from
    /// y = 833), so a coordinate tap there selects the Goal tab and the test ends on Profile.
    /// swipeUp and short drags did not move this Form on CI. So when the row's tap point is not
    /// above the tab bar, the row is brought up with a long, slow drag that starts on the left
    /// margin of the Form, and it is only tapped once the point is clear of the tab bar.
    private func pressPickerRow(_ control: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            guard control.exists else { break }
            if pickerTapIsClear(control, in: app) { break }
            dragFormUp(app)
        }
        XCTAssertTrue(
            pickerTapIsClear(control, in: app),
            "Picker row stays behind the tab bar\n\(app.debugDescription)"
        )
        UITestDriver.press(app, control)
    }

    /// True when the point UITestDriver.press taps on the control is above the tab bar.
    private func pickerTapIsClear(_ control: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = control.frame
        guard frame.width > 1, frame.height > 1 else { return false }
        let y = frame.height > 80 ? frame.minY + 72 : frame.midY
        let tabBar = app.tabBars.firstMatch
        let limit = tabBar.exists ? tabBar.frame.minY : app.frame.maxY
        return y < limit - 4 && frame.minY > app.navigationBars.firstMatch.frame.maxY
    }

    /// A menu-style Picker stays open after it is opened; pick the current choice ("System") to close it
    /// without changing the language, so the back button is reachable again.
    private func closePickerMenu(_ app: XCUIApplication) {
        let current = app.buttons["System"].firstMatch
        if current.waitForExistence(timeout: 2), current.isHittable {
            current.tap()
        }
    }

    /// Back to the Settings hub from a page, a pushed picker, or an open menu (the first tap may only close it).
    private func backToSettings(_ app: XCUIApplication) {
        for _ in 0..<4 {
            if app.navigationBars["Settings"].waitForExistence(timeout: 1) { return }
            // The back button is found by its identifier: its label is the previous screen's title,
            // which is not always "Settings" (e.g. on a pushed picker).
            let backButton = app.navigationBars.buttons["BackButton"].firstMatch
            if backButton.exists, backButton.isHittable {
                backButton.tap()
                continue
            }
            let first = app.navigationBars.buttons.firstMatch
            if first.exists, first.isHittable { first.tap() }
        }
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3), app.debugDescription)
    }
}

/// Runs last so the other UI tests still have their rows.
final class ZDeleteAllDataUITests: XCTestCase {
    func testDeleteAllClearsSeededDiesel() {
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

        app.tabBars.buttons["Journal"].tap()
        UITestDriver.tap(app, "journalToolsMenu")
        UITestDriver.tap(app, "qa.open.settings")
        // The P0 backup status row pushes "Delete all data" down behind the tab bar; bring it up first.
        scrollRowIntoVisibleBand(UITestDriver.any(app, "truckorig.settings.deleteAll"), in: app)
        UITestDriver.tap(app, "truckorig.settings.deleteAll")
        UITestDriver.tap(app, "qa.deleteAll.continue")
        UITestDriver.tap(app, "qa.deleteAll.confirm")
        let reset = app.navigationBars["What’s your name?"]
        XCTAssertTrue(reset.waitForExistence(timeout: 8), app.debugDescription)
    }
}

/// Slow drag upward on the left edge of the screen, with a hold so the Form does not fling.
/// Drags the Settings form until the row (or its press point) sits between the navigation bar
/// and the tab bar, so a coordinate tap lands on the row and not on a bar.
fileprivate func scrollRowIntoVisibleBand(_ row: XCUIElement, in app: XCUIApplication) {
    _ = UITestDriver.reveal(row, in: app)
    for _ in 0..<6 {
        guard row.exists else { return }
        let frame = row.frame
        let navBar = app.navigationBars.firstMatch
        let top = navBar.exists ? navBar.frame.maxY : app.frame.minY
        let tabBar = app.tabBars.firstMatch
        let bottom = tabBar.exists ? tabBar.frame.minY : app.frame.maxY
        let y = frame.height > 80 ? frame.minY + 72 : frame.midY
        if frame.minY >= top && y < bottom - 4 { return }
        if frame.minY < top {
            dragFormDown(app)
        } else {
            dragFormUp(app)
        }
    }
}

/// Slow drag downward on the left side of the screen, the reverse of dragFormUp.
fileprivate func dragFormDown(_ app: XCUIApplication) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.35))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.75))
    start.press(forDuration: 0.3, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
}

fileprivate func dragFormUp(_ app: XCUIApplication) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.75))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.35))
    start.press(forDuration: 0.3, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
}
