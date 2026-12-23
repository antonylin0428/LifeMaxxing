import XCTest

/// Credentials for the dev-stack-only test account this UI test signs in
/// with are intentionally NOT hardcoded here - set PEAK_DEV_TEST_EMAIL /
/// PEAK_DEV_TEST_PASSWORD as environment variables on the test scheme (or
/// via `xcodebuild test ... -destination ...` which inherits the calling
/// shell's environment) before running this target.
final class PersonalGoalsUITests: XCTestCase {
    private let devEmail = ProcessInfo.processInfo.environment["PEAK_DEV_TEST_EMAIL"] ?? ""
    private let devPassword = ProcessInfo.processInfo.environment["PEAK_DEV_TEST_PASSWORD"] ?? ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(devEmail.isEmpty || devPassword.isEmpty,
                      "Set PEAK_DEV_TEST_EMAIL and PEAK_DEV_TEST_PASSWORD (dev-stack test account) to run this test.")
    }

    /// Signs in with the real dev test account via the actual Sign In screen,
    /// navigates into the Personal Goal category, and exercises the
    /// redesigned main page + log-progress sheet end to end.
    /// First match that's actually on-screen - MainTabView appears to keep
    /// every tab's content mounted simultaneously (off-screen tabs' elements
    /// still show up in the accessibility tree), so a plain `firstMatch` can
    /// resolve to an identically-labeled element on a different, invisible
    /// tab (e.g. Profile's "Category Settings" list also has a "Personal
    /// Goal" row).
    private func firstHittable(_ query: XCUIElementQuery, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            for element in query.allElementsBoundByIndex where element.isHittable {
                return element
            }
            usleep(200_000)
        }
        return nil
    }

    func testSignInAndLogProgressOnExistingGoal() throws {
        let app = XCUIApplication()
        app.launch()

        // The simulator may already have a restored session from a previous
        // test run (Amplify's Keychain persists across separate app
        // launches) - only drive the Welcome -> Sign In flow if it's
        // actually showing.
        let signInEntry = app.buttons["Sign In"]
        if signInEntry.waitForExistence(timeout: 5) {
            signInEntry.tap()

            // ThemedTextField renders its placeholder as a separate overlaid
            // Text, not the field's own accessibility label - so these are
            // targeted positionally (there's exactly one of each on this screen).
            let emailField = app.textFields.firstMatch
            XCTAssertTrue(emailField.waitForExistence(timeout: 10), "Email field not found on Sign In screen")
            emailField.tap()
            emailField.typeText(devEmail)

            let passwordField = app.secureTextFields.firstMatch
            XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
            passwordField.tap()
            passwordField.typeText(devPassword)

            app.buttons["Sign In"].tap()
        }

        // Give the network round trip + onboarding-status resolution time.
        guard let personalGoalCard = firstHittable(app.buttons.matching(NSPredicate(format: "label == 'Personal Goal'")), timeout: 20) else {
            XCTFail("Did not reach Home / find an on-screen Personal Goal category card after sign in")
            return
        }
        personalGoalCard.tap()

        let myGoalsHeader = app.staticTexts["My Goals"]
        XCTAssertTrue(myGoalsHeader.waitForExistence(timeout: 10), "Personal Goals main page ('My Goals' header) did not load")

        // "Learn Spanish" was created via the API earlier this session and
        // should already be in the list.
        let goalRow = app.staticTexts["Learn Spanish"]
        XCTAssertTrue(goalRow.waitForExistence(timeout: 10), "Expected existing goal 'Learn Spanish' not found in the list")

        guard let logProgressButton = firstHittable(app.buttons.matching(NSPredicate(format: "label == 'Log Progress'")), timeout: 5) else {
            XCTFail("Log Progress button not found on the goal row")
            return
        }
        logProgressButton.tap()

        let noteEditor = app.textViews.firstMatch
        XCTAssertTrue(noteEditor.waitForExistence(timeout: 5), "Log Progress sheet's note editor not found")
        noteEditor.tap()
        noteEditor.typeText("UI test progress note")

        guard let saveButton = firstHittable(app.buttons.matching(NSPredicate(format: "label == 'Log Progress'")), timeout: 5) else {
            XCTFail("Log Progress sheet's save button not found")
            return
        }
        saveButton.tap()

        let loggedState = app.staticTexts["✓ Progress logged today"]
        XCTAssertTrue(loggedState.waitForExistence(timeout: 10), "Row did not transition to the logged state after saving progress")

        // Navigate into the goal detail page.
        goalRow.tap()
        let detailLoaded = app.navigationBars["Learn Spanish"].waitForExistence(timeout: 10)
            || app.staticTexts["Learn Spanish"].waitForExistence(timeout: 10)
        XCTAssertTrue(detailLoaded, "Goal detail page did not load after tapping the row")
    }
}
