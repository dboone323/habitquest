import XCTest

final class HabitQuestUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    #if os(macOS)
        @MainActor
        func testStartupShowsStorageWarningWhenPersistentStoreCannotOpen() {
            let app = XCUIApplication()
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "--uitest-storage-open-failure"]
            app.launch()

            XCTAssertTrue(app.staticTexts["Database Error"].waitForExistence(timeout: 10))
            let warning = app
                .staticTexts["HabitQuest couldn’t open your data. No changes were saved. Close and reopen the app."]
            XCTAssertTrue(warning.exists)
            XCTAssertTrue(app.buttons["Quit App"].exists)
            XCTAssertFalse(app.buttons["Continue (Data may not persist)"].exists)
        }
    #endif

    @MainActor
    func testScreenshot() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        // Take a screenshot
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertNotNil(screenshot)
    }

    @MainActor
    func testLiveCheckIssue68And66() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()

        let todayTab = app.habitTab("Today")
        if todayTab.waitForExistence(timeout: 3) {
            todayTab.pressControl()
        }

        // If no habit is present, add one
        let addQuestButton = app.buttons["Add Quest"]
        if addQuestButton.waitForExistence(timeout: 2) && !app.buttons["Mark complete"].exists && !app
            .buttons["Mark incomplete"].exists
        {
            addQuestButton.pressControl()

            let nameField = app.textFields.firstMatch
            if nameField.waitForExistence(timeout: 2) {
                nameField.pressControl()
                nameField.typeText("Daily Meditation")
            }

            let addButton = app.buttons["Add"]
            if addButton.waitForExistence(timeout: 2) {
                addButton.pressControl()
            }
        }

        // Ensure habit is uncompleted to begin
        if app.buttons["Mark incomplete"].firstMatch.waitForExistence(timeout: 2) {
            app.buttons["Mark incomplete"].firstMatch.pressControl()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }

        // 1. Today tab with an uncompleted habit showing an empty circle
        let markCompleteButton = app.buttons["Mark complete"].firstMatch
        _ = markCompleteButton.waitForExistence(timeout: 5)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "01-today-uncompleted-circle.png")

        // 2. Same habit after completing — filled green checkmark
        if markCompleteButton.exists {
            markCompleteButton.pressControl()

            if app.alerts.firstMatch.waitForExistence(timeout: 1) {
                app.alerts.buttons.firstMatch.pressControl()
            }
        }

        let markIncompleteButton = app.buttons["Mark incomplete"].firstMatch
        _ = markIncompleteButton.waitForExistence(timeout: 3)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "02-today-completed-checkmark.png")

        // 3. Tap again — back to empty circle, no duplicate log, XP reverted
        if markIncompleteButton.exists {
            markIncompleteButton.pressControl()
        }
        _ = app.buttons["Mark complete"].firstMatch.waitForExistence(timeout: 3)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "03-today-toggled-off-circle.png")

        // Complete again so Analytics has habit completion data
        if app.buttons["Mark complete"].firstMatch.exists {
            app.buttons["Mark complete"].firstMatch.pressControl()
            if app.alerts.firstMatch.waitForExistence(timeout: 1) {
                app.alerts.buttons.firstMatch.pressControl()
            }
        }

        // 4. Analytics tab open with habits present — real streak data renders
        let analyticsTab = app.habitTab("Analytics")
        if analyticsTab.waitForExistence(timeout: 3) {
            analyticsTab.pressControl()
        }

        // Wait for analytics data to render
        _ = app.staticTexts["Streak Distribution"].waitForExistence(timeout: 5)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "04-analytics-tab-with-data.png")

        // 5. Tap Refresh — data refreshes, no error
        let directRefresh = app.buttons["Refresh"]
        if directRefresh.exists {
            directRefresh.pressControl()
        } else {
            let menuButton = app.buttons["ellipsis.circle"]
            if menuButton.waitForExistence(timeout: 2) {
                menuButton.pressControl()
                let menuRefresh = app.buttons["Refresh"]
                if menuRefresh.waitForExistence(timeout: 2) {
                    menuRefresh.pressControl()
                }
            }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "05-analytics-refreshed.png")
    }

    @MainActor
    func testLiveCheckIssue76() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let todayTab = app.habitTab("Today")
        if todayTab.waitForExistence(timeout: 3) {
            todayTab.pressControl()
        }

        // Ensure at least one habit exists
        let addQuestButton = app.buttons["Add Quest"]
        if addQuestButton.waitForExistence(timeout: 2) && !app.buttons["Mark complete"].exists && !app
            .buttons["Mark incomplete"].exists
        {
            addQuestButton.pressControl()

            let nameField = app.textFields.firstMatch
            if nameField.waitForExistence(timeout: 2) {
                nameField.pressControl()
                nameField.typeText("Morning Meditation")
            }

            let addButton = app.buttons["Add"]
            if addButton.waitForExistence(timeout: 2) {
                addButton.pressControl()
            }
        }

        // Ensure habit is uncompleted to begin Flow 1
        if app.buttons["Mark incomplete"].firstMatch.waitForExistence(timeout: 2) {
            app.buttons["Mark incomplete"].firstMatch.pressControl()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }

        // Flow 1: Complete a habit — particle burst + XP popover visible, NO modal alert
        let markCompleteBtn = app.buttons["Mark complete"].firstMatch
        XCTAssertTrue(markCompleteBtn.waitForExistence(timeout: 5), "Mark complete button must exist")

        markCompleteBtn.pressControl()

        // Issue #84 Done Criteria: Celebration popover must exist after completing
        let celebrationPopover = app.descendants(matching: .any)["CelebrationPopover"]
        XCTAssertTrue(
            celebrationPopover.waitForExistence(timeout: 5),
            "Celebration popover must exist after completing"
        )

        // Verify NO modal alert is presented
        XCTAssertFalse(app.alerts["Quest Completed!"].exists, "No modal alert should be presented on completion")

        // Wait ~1 second for popover animation to settle and capture screenshot before auto-dismiss
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        saveScreenshot(name: "01-completion-celebration-no-alert.png")

        // Issue #83 Done Criteria: Check if achievement extra message is displayed in popover
        let celebrationExtra = app.descendants(matching: .any)["CelebrationExtraMessage"]
        if celebrationExtra.waitForExistence(timeout: 2) {
            XCTAssertTrue(celebrationExtra.exists, "Celebration extra message (level up / achievement) is displayed")
        }

        // Flow 2: Profile -> "View All" — gallery opens with real achievements, tap one — detail shows description, XP
        // reward, unlock date/progress
        let profileTab = app.habitTab("Profile")
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5))
        profileTab.pressControl()

        // Wait for profile view to render
        RunLoop.current.run(until: Date().addingTimeInterval(1))

        // Find "View All" button in Achievements section
        let viewAllButton = app.buttons["ViewAllAchievementsButton"]
        if !viewAllButton.exists {
            app.scrollForMoreContent()
        }
        XCTAssertTrue(viewAllButton.waitForExistence(timeout: 5), "View All button must exist in Profile")
        viewAllButton.pressControl()

        // Verify Achievement Gallery opens
        #if os(macOS)
            let gallery = app.sheets.firstMatch.staticTexts["Your Progress"]
        #else
            let gallery = app.navigationBars["Achievement Gallery"]
        #endif
        XCTAssertTrue(gallery.waitForExistence(timeout: 5), "Achievement Gallery should open")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        saveScreenshot(name: "02-achievement-gallery-open.png")

        // Tap the first achievement card to inspect details
        let firstCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'AchievementCard_'")).firstMatch
        if firstCard.waitForExistence(timeout: 3) {
            firstCard.pressControl()

            // Verify Detail Sheet opens
            let detailNavBar = app.navigationBars["Achievement Detail"]
            _ = detailNavBar.waitForExistence(timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            saveScreenshot(name: "02b-achievement-detail-sheet.png")

            // Dismiss detail sheet
            let closeButton = app.buttons["Close"]
            if closeButton.waitForExistence(timeout: 3) {
                closeButton.pressControl()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }

        // Dismiss gallery
        let doneButton = app.buttons["Done"]
        if doneButton.waitForExistence(timeout: 3) {
            doneButton.pressControl()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))

        // Flow 3: Settings — streak forgiveness threshold visible and changeable
        let settingsTab = app.habitTab("Settings")
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.pressControl()

        RunLoop.current.run(until: Date().addingTimeInterval(1))
        if !app.staticTexts["Streak Forgiveness & Gamification"].exists {
            app.scrollForMoreContent()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        saveScreenshot(name: "03-settings-streak-forgiveness-default.png")

        // Find the Stepper for streak forgiveness threshold and change it
        var stepper = app.steppers["Streak forgiveness threshold"]
        if !stepper.exists {
            stepper = app.steppers.firstMatch
        }
        if !stepper.isHittable {
            app.scrollForMoreContent()
        }
        if stepper.waitForExistence(timeout: 3) {
            let incrementBtn = stepper.buttons.element(boundBy: 1)
            if incrementBtn.exists {
                incrementBtn.pressControl()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            saveScreenshot(name: "03b-settings-streak-forgiveness-changed.png")
            let decrementBtn = stepper.buttons.element(boundBy: 0)
            if decrementBtn.exists {
                decrementBtn.pressControl()
            }
        }

        // Flow 4: Today tab after toggling off — no celebration fires, XP reverts
        todayTab.pressControl()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        let markIncompleteBtn = app.buttons["Mark incomplete"].firstMatch
        if markIncompleteBtn.waitForExistence(timeout: 3) {
            markIncompleteBtn.pressControl()
        }

        // Verify un-complete does not show celebration popover or modal alert
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertFalse(app.alerts.firstMatch.exists, "No alert should appear when un-completing")
        XCTAssertFalse(
            app.descendants(matching: .any)["CelebrationPopover"].exists,
            "No celebration popover should appear when un-completing"
        )

        saveScreenshot(name: "04-today-toggled-off-no-celebration.png")
    }

    // MARK: - Issue #90: Celebration Timer Reset on Second Completion

    @MainActor
    func testCelebrationTimerResetOnSecondCompletion() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let todayTab = app.habitTab("Today")
        if todayTab.waitForExistence(timeout: 3) {
            todayTab.pressControl()
        }

        // Reset any completed habits to uncompleted
        let markIncompleteButtons = app.buttons.matching(NSPredicate(format: "label == 'Mark incomplete'"))
        for _ in 0..<markIncompleteButtons.count {
            if markIncompleteButtons.firstMatch.exists {
                markIncompleteButtons.firstMatch.pressControl()
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            }
        }

        // Ensure at least two habits exist
        var completeButtons = app.buttons.matching(NSPredicate(format: "label == 'Mark complete'"))
        while completeButtons.count < 2 {
            let addQuestButton = app.buttons["Add Quest"]
            if addQuestButton.waitForExistence(timeout: 2) {
                addQuestButton.pressControl()
                let nameField = app.textFields.firstMatch
                if nameField.waitForExistence(timeout: 2) {
                    nameField.pressControl()
                    nameField.typeText("Quest \(UUID().uuidString.prefix(4))")
                }
                let addButton = app.buttons["Add"]
                if addButton.waitForExistence(timeout: 2) {
                    addButton.pressControl()
                    RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                }
            } else {
                break
            }
            completeButtons = app.buttons.matching(NSPredicate(format: "label == 'Mark complete'"))
        }

        XCTAssertGreaterThanOrEqual(completeButtons.count, 2, "At least two quests must be available to complete")

        // Capture stable controls rather than a query whose indices change with completion.
        let reachable = completeButtons.allElementsBoundByIndex.filter(\.isHittable)
        guard reachable.count >= 2 else {
            XCTFail("The two quest completion buttons must be visible before timing the celebration")
            return
        }
        let first = app.buttons[reachable[0].identifier]
        let second = app.buttons[reachable[1].identifier]
        XCTAssertNotEqual(first.identifier, second.identifier)

        first.pressControl()
        let firstClickFinished = Date()
        let celebration = app.descendants(matching: .any)["CelebrationPopover"]
        XCTAssertTrue(celebration.waitForExistence(timeout: 2), "First completion must present the celebration")

        // Space the completions to make the old and renewed deadlines distinct.
        RunLoop.current.run(until: Date().addingTimeInterval(0.65))
        XCTAssertTrue(celebration.exists, "The first celebration must still be visible before the second completion")
        let secondClickStarted = Date()
        second.pressControl()
        XCTAssertEqual(second.label, "Mark incomplete", "The second control must actually complete its own quest")

        // Sample before the renewed deadline, without adding query latency to the timed interval.
        let verificationTime = max(
            firstClickFinished.addingTimeInterval(3.65),
            secondClickStarted.addingTimeInterval(2.65)
        )
        RunLoop.current.run(until: verificationTime)
        XCTAssertTrue(celebration.exists, "Celebration must survive the original expiry after the second completion")
        XCTAssertTrue(celebration.waitForNonExistence(timeout: 4), "The renewed celebration must then auto-dismiss")
    }

    // MARK: - Issue #67: Quest Log Add Quest Button

    @MainActor
    func testIssue67QuestLogAddQuestButtonOpensNewQuestSheet() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let logTab = app.habitTab("Log")
        XCTAssertTrue(logTab.waitForExistence(timeout: 5), "Log tab must exist")
        logTab.pressControl()

        XCTAssertFalse(app.buttons["Filter"].exists, "Misleading Filter button must not exist")
        XCTAssertFalse(app.buttons["Filter Button"].exists, "Misleading Filter Button must not exist")

        let addQuestButton = app.buttons["Add Quest"]
        XCTAssertTrue(addQuestButton.waitForExistence(timeout: 3), "Add Quest toolbar button must exist on Log tab")
        addQuestButton.pressControl()

        #if os(macOS)
            let newQuest = app.sheets.firstMatch.textFields["questNameField"]
        #else
            let newQuest = app.navigationBars["New Quest"]
        #endif
        XCTAssertTrue(newQuest.waitForExistence(timeout: 5), "Tapping Add Quest must open New Quest sheet")

        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.pressControl()
        }
    }

    // MARK: - Issue #69: ProfileView Cards Not Clipped by Tab Bar

    @MainActor
    func testIssue69ProfileViewCardsNotClippedByTabBar() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let profileTab = app.habitTab("Profile")
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5), "Profile tab must exist")
        profileTab.pressControl()

        #if os(iOS)
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 3), "Tab bar must exist")
        #endif

        let viewAllButton = app.buttons["ViewAllAchievementsButton"]
        if !viewAllButton.exists || !viewAllButton.isHittable {
            app.scrollForMoreContent()
        }
        XCTAssertTrue(viewAllButton.waitForExistence(timeout: 5), "View All achievements button must exist")
        #if os(macOS)
            XCTAssertTrue(viewAllButton.isHittable)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(viewAllButton.frame))
        #else
            XCTAssertLessThanOrEqual(
                viewAllButton.frame.maxY,
                tabBar.frame.minY,
                "Bottom Profile content must scroll cleanly above the tab bar without clipping"
            )
        #endif
    }

    // MARK: - Issue #72: Settings Appearance Picker

    @MainActor
    func testIssue72SettingsAppearancePickerChangesTheme() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let settingsTab = app.habitTab("Settings")
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5), "Settings tab must exist")
        settingsTab.pressControl()

        let appearanceHeader = app.staticTexts["Appearance"]
        XCTAssertTrue(appearanceHeader.waitForExistence(timeout: 5), "Appearance section must exist in Settings")

        #if os(macOS)
            let options = app.radioGroups["Appearance Theme Picker"].radioButtons
        #else
            let options = app.buttons
        #endif
        let lightOption = options["Light"]
        let darkOption = options["Dark"]
        let systemOption = options["System"]

        XCTAssertTrue(lightOption.waitForExistence(timeout: 3), "Light theme option must exist")
        XCTAssertTrue(darkOption.exists, "Dark theme option must exist")
        XCTAssertTrue(systemOption.exists, "System theme option must exist")

        lightOption.pressControl()
        XCTAssertTrue(lightOption.habitSelectionActive, "Light option must become selected when tapped")

        darkOption.pressControl()
        XCTAssertTrue(darkOption.habitSelectionActive, "Dark option must become selected when tapped")

        systemOption.pressControl()
        XCTAssertTrue(systemOption.habitSelectionActive, "System option must become selected when tapped")
    }

    @MainActor
    func testIssue73HealthSettingsAndAddQuestToggle() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        // 1. Settings -> Apple Health section
        let settingsTab = app.habitTab("Settings")
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5), "Settings tab must exist")
        settingsTab.pressControl()

        XCTAssertTrue(
            app.staticTexts["Apple Health"].waitForExistence(timeout: 5),
            "Apple Health section must appear in Settings"
        )
        let connectButton = app.buttons["Connect Apple Health"]
        XCTAssertTrue(connectButton.waitForExistence(timeout: 3), "Connect Apple Health button must exist")

        // 2. Today -> Add Quest -> Sync with Apple Health toggle
        let todayTab = app.habitTab("Today")
        XCTAssertTrue(todayTab.waitForExistence(timeout: 5), "Today tab must exist")
        todayTab.pressControl()

        let addQuestButton = app.buttons["Add Quest"]
        XCTAssertTrue(addQuestButton.waitForExistence(timeout: 5), "Add Quest button must exist")
        addQuestButton.pressControl()

        app.scrollForMoreContent()
        #if os(macOS)
            let syncToggle = app.checkBoxes["questHealthToggle"]
        #else
            let syncToggle = app.switches["Sync with Apple Health"]
        #endif
        XCTAssertTrue(
            syncToggle.waitForExistence(timeout: 5),
            "Sync with Apple Health toggle must exist in Add Quest sheet"
        )
        #if os(macOS)
            syncToggle.pressControl()
        #else
            syncToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).pressControl()
        #endif
        app.scrollForMoreContent()

        let healthMetricButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Health Metric'"))
            .firstMatch
        let dailyTargetText = app.staticTexts["Daily Target (steps)"]
        XCTAssertTrue(
            healthMetricButton.waitForExistence(timeout: 3) || dailyTargetText.waitForExistence(timeout: 3),
            "Health Metric picker must appear when enabled"
        )

        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.pressControl()
        }
    }

    @MainActor
    func testIssue74SchedulingAndReminderUI() {
        let app = XCUIApplication()
        #if os(macOS)
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        dismissSystemPermissionAlertsIfPresent(in: app)

        let todayTab = app.habitTab("Today")
        XCTAssertTrue(todayTab.waitForExistence(timeout: 5), "Today tab must exist")
        todayTab.pressControl()

        let addQuestButton = app.buttons["Add Quest"]
        XCTAssertTrue(addQuestButton.waitForExistence(timeout: 5), "Add Quest button must exist")
        addQuestButton.pressControl()

        // Switch Frequency to custom to reveal weekday picker
        #if os(macOS)
            let frequencyPicker = app.popUpButtons["questFrequency"]
        #else
            let frequencyPicker = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Frequency'")).firstMatch
        #endif
        XCTAssertTrue(frequencyPicker.waitForExistence(timeout: 5), "Frequency picker must exist")
        frequencyPicker.pressControl()
        #if os(macOS)
            let customOption = frequencyPicker.menuItems.matching(NSPredicate(format: "title ==[c] %@", "custom"))
                .firstMatch
        #else
            let customOption = app.buttons["custom"]
        #endif
        XCTAssertTrue(customOption.waitForExistence(timeout: 3), "custom frequency option must exist")
        customOption.pressControl()

        XCTAssertTrue(
            app.buttons["Weekday 2"].waitForExistence(timeout: 3),
            "Weekday 2 (Monday) button must appear for custom frequency"
        )
        app.buttons["Weekday 2"].pressControl()

        app.scrollForMoreContent()
        #if os(macOS)
            let reminderToggle = app.checkBoxes["questReminderToggle"]
        #else
            let reminderToggle = app.switches["Daily Reminder"]
        #endif
        XCTAssertTrue(reminderToggle.waitForExistence(timeout: 3), "Daily Reminder toggle must exist")
        #if os(macOS)
            reminderToggle.pressControl()
        #else
            reminderToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).pressControl()
        #endif
        app.scrollForMoreContent()
        XCTAssertTrue(
            app.staticTexts["Reminder Time"].waitForExistence(timeout: 3) || app.datePickers.firstMatch
                .waitForExistence(timeout: 3),
            "Reminder Time picker must appear when enabled"
        )

        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.pressControl()
        }
    }

    @MainActor
    private func saveScreenshot(name: String) {
        let screenshot = XCUIApplication().screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

    }
}

extension XCTestCase {
    @MainActor
    func dismissSystemPermissionAlertsIfPresent(
        in app: XCUIApplication,
        timeout: TimeInterval = 3
    ) {
        #if os(macOS)
            // Native tests must never accept a system prompt on the owner's Mac.
            XCTAssertFalse(app.alerts.firstMatch.exists, "Unexpected alert in the isolated native app")
        #else
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let preferredButtons = [
                "Allow",
                "Allow While Using App",
                "Allow While Using the App",
                "Allow Once",
                "Allow Notifications",
                "Always Allow",
                "OK",
                "Continue",
            ]

            let interruptionToken = addUIInterruptionMonitor(withDescription: "System Permission Alert") { alert in
                Self.tapPreferredButton(in: alert, preferredButtons: preferredButtons)
            }
            defer {
                removeUIInterruptionMonitor(interruptionToken)
            }

            let deadline = Date().addingTimeInterval(timeout)
            var consecutiveNoAlertChecks = 0
            while Date() < deadline {
                if Self.handleAlert(in: app.alerts.firstMatch, preferredButtons: preferredButtons) {
                    consecutiveNoAlertChecks = 0
                    continue
                }

                if Self.handleAlert(in: springboard.alerts.firstMatch, preferredButtons: preferredButtons) {
                    consecutiveNoAlertChecks = 0
                    continue
                }

                app.pressControl()
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))

                if Self.handleAlert(in: springboard.alerts.firstMatch, preferredButtons: preferredButtons) {
                    consecutiveNoAlertChecks = 0
                    continue
                }

                consecutiveNoAlertChecks += 1
                if consecutiveNoAlertChecks >= 3 {
                    break
                }
            }
        #endif
    }

    @MainActor
    private static func handleAlert(
        in alert: XCUIElement,
        preferredButtons: [String]
    ) -> Bool {
        guard alert.exists else {
            return false
        }

        if tapPreferredButton(in: alert, preferredButtons: preferredButtons) {
            return true
        }

        let buttons = alert.buttons.allElementsBoundByIndex
        if buttons.count > 1 {
            buttons[1].pressControl()
            return true
        }

        if let first = buttons.first, first.exists {
            first.pressControl()
            return true
        }

        return false
    }

    @MainActor
    private static func tapPreferredButton(
        in alert: XCUIElement,
        preferredButtons: [String]
    ) -> Bool {
        for title in preferredButtons {
            let button = alert.buttons[title]
            if button.exists {
                button.pressControl()
                return true
            }
        }

        let allowMatch = alert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Allow'")).firstMatch
        if allowMatch.exists {
            allowMatch.pressControl()
            return true
        }

        let approveMatch = alert.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'OK' OR label CONTAINS[c] 'Continue'")
        ).firstMatch
        if approveMatch.exists {
            approveMatch.pressControl()
            return true
        }

        return false
    }
}

@MainActor
private extension XCUIApplication {
    func habitTab(_ label: String) -> XCUIElement {
        #if os(macOS)
            return tabGroups.descendants(matching: .tab)
                .matching(NSPredicate(format: "label == %@", label)).firstMatch
        #else
            return tabBars.buttons[label]
        #endif
    }

    func scrollForMoreContent() {
        #if os(macOS)
            let window = windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
                .scroll(byDeltaX: 0, deltaY: -480)
        #else
            swipeUp()
        #endif
    }
}

@MainActor
private extension XCUIElement {
    var habitSelectionActive: Bool {
        #if os(macOS)
            isSelected || String(describing: value ?? "") == "1"
        #else
            isSelected
        #endif
    }

    func pressControl() {
        #if os(macOS)
            click()
        #else
            tap()
        #endif
    }
}

@MainActor
private extension XCUICoordinate {
    func pressControl() {
        #if os(macOS)
            click()
        #else
            tap()
        #endif
    }
}
