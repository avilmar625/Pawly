import XCTest

final class PawlyAuthenticationUITests: XCTestCase {
    @MainActor func testResetAsksForEmailAndShowsPrivateConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-PawlyLocalEmulators", "-PawlyResetTestSession"]
        app.launch()
        let reset = app.buttons["auth.reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 12))
        if !reset.isHittable { app.swipeUp() }
        reset.tap()
        let prompt = app.alerts.firstMatch
        let address = prompt.textFields.firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        let send = prompt.buttons["Enviar enlace"]
        XCTAssertFalse(send.isEnabled)
        address.tap()
        address.typeText("reset@example.test")
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let message = app.alerts.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Si hay una cuenta"))
        XCTAssertTrue(message.firstMatch.waitForExistence(timeout: 10))
        app.alerts.buttons["Aceptar"].tap()
        XCTAssertTrue(app.buttons["auth.submit"].exists)
    }

    @MainActor func testPasswordSurvivesVisibilityAndModeChanges() {
        let app = XCUIApplication()
        app.launchArguments = ["-PawlyLocalEmulators", "-PawlyResetTestSession"]
        app.launch()
        let password = app.secureTextFields["auth.password"]
        XCTAssertTrue(password.waitForExistence(timeout: 12))
        password.tap()
        password.typeText("pawly-fixture")
        app.buttons["auth.showPassword"].tap()
        XCTAssertEqual(app.textFields["auth.password"].value as? String, "pawly-fixture")
        XCTAssertFalse(app.buttons["auth.submit"].isEnabled)
        app.swipeUp()
        app.buttons["auth.switchMode"].tap()
        XCTAssertTrue(app.textFields["auth.person"].exists)
        app.buttons["auth.showPassword"].tap()
        XCTAssertTrue(app.secureTextFields["auth.password"].exists)
        app.buttons["auth.showPassword"].tap()
        XCTAssertEqual(app.textFields["auth.password"].value as? String, "pawly-fixture")
        XCTAssertFalse(app.buttons["auth.submit"].isEnabled)
    }
}
