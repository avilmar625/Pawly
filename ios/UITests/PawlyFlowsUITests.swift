import XCTest

extension PawlyPetNavigationUITests {
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0 ..< 5 where !element.exists || !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor private func openPeople(_ title: String, in app: XCUIApplication) {
        app.tabBars.buttons.element(boundBy: 3).tap()
        let people = app.buttons["more.people"]
        reveal(people, in: app)
        people.tap()
        let link = app.buttons[title]
        reveal(link, in: app)
        link.tap()
    }

    @MainActor func testHomePhotoReturnsToToday() async throws {
        let (app, _) = try await launchSignedIn(verified: true, fixtures: true)
        let photo = app.buttons["home.photo"]
        reveal(photo, in: app)
        photo.tap()
        let fixture = app.buttons["Fixture"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 8))
        fixture.tap()
        let save = app.buttons["Guardar"]
        XCTAssertTrue(save.waitForExistence(timeout: 6))
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        photo.tap()
        XCTAssertTrue(fixture.waitForExistence(timeout: 8))
        fixture.tap()
        let close = app.buttons["diary.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 6))
        XCTAssertTrue(photo.isHittable)
    }

    @MainActor func testReopenDiaryWithMixedMedia() async throws {
        let (app, _) = try await launchSignedIn(verified: true, routines: true, fixtures: true)
        let diary = app.buttons["pet.section.2"]
        let photo = app.buttons["Abrir fotografía"].firstMatch
        let video = app.buttons["Reproducir vídeo"].firstMatch
        let close = app.buttons["Cerrar"].firstMatch
        diary.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 12))
        XCTAssertTrue(video.waitForExistence(timeout: 6))
        photo.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        app.swipeLeft()
        close.tap()
        app.buttons["pet.section.0"].tap()
        XCTAssertTrue(diary.waitForExistence(timeout: 6))
        diary.tap()
        XCTAssertTrue(video.waitForExistence(timeout: 12))
        video.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 6))
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor func testHealthLogSaveReturnsToHealth() async throws {
        let (app, _) = try await launchSignedIn(verified: true)
        app.buttons["pet.section.1"].tap()
        let add = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "careLogs.add")).firstMatch
        reveal(add, in: app)
        add.tap()
        let save = app.buttons["Guardar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let share = app.buttons["pet.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 15))
        share.tap()
        XCTAssertTrue(app.buttons["Cerrar"].waitForExistence(timeout: 6))
        app.buttons["Cerrar"].tap()
        XCTAssertTrue(share.waitForExistence(timeout: 6))
    }

    @MainActor func testAddPet() async throws {
        let (app, header) = try await launchSignedIn(empty: true)
        let add = app.buttons["onboarding.addPet"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let name = app.textFields["Nombre"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        name.tap()
        name.typeText("Luna")
        app.buttons["Guardar"].tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Luna'"), object: header)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
    }

    @MainActor func testSaveReminder() async throws {
        let (app, _) = try await launchSignedIn(verified: true)
        app.buttons["pet.section.3"].tap()
        app.buttons["Recordatorios"].firstMatch.tap()
        app.buttons["Crear recordatorio"].tap()
        let field = app.textFields["Qué hay que recordar"]
        field.tap()
        field.typeText("Control de peso")
        app.buttons["Guardar"].tap()
        XCTAssertTrue(app.buttons["Control de peso"].waitForExistence(timeout: 10))
    }

    @MainActor func testPublishPhoto() async throws {
        let (app, _) = try await launchSignedIn(verified: true, fixtures: true)
        app.tabBars.buttons.element(boundBy: 1).tap()
        app.buttons["Crear publicación"].tap()
        app.buttons["post.fixturePhoto"].tap()
        let publish = app.buttons["Publicar"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: publish)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        publish.tap()
        XCTAssertTrue(app.descendants(matching: .any)["feed.photo"].firstMatch.waitForExistence(timeout: 12))
    }

    @MainActor func testSendChatMessage() async throws {
        let (app, _) = try await launchSignedIn(verified: true, chat: true)
        app.tabBars.buttons.element(boundBy: 1).tap()
        app.buttons["community.inbox"].tap()
        let row = app.buttons["chat.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        let field = app.descendants(matching: .any)["chat.draft"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Hola Ada")
        app.buttons["Enviar"].tap()
        XCTAssertTrue(app.staticTexts["Hola Ada"].waitForExistence(timeout: 10))
    }

    @MainActor func testBackupAndRestore() async throws {
        let (app, _) = try await launchSignedIn(verified: true, fixtures: true)
        openPeople("Copias de seguridad", in: app)
        app.buttons["Crear copia de seguridad"].tap()
        XCTAssertTrue(app.buttons["Compartir o guardar el archivo"].waitForExistence(timeout: 15))
        let restore = app.buttons["Seleccionar archivo de copia"]
        reveal(restore, in: app)
        restore.tap()
        let result = app.staticTexts["backup.result"]
        reveal(result, in: app)
        XCTAssertTrue(result.label.contains("Restauración finalizada"))
    }

    @MainActor func testQueueAccountDeletion() async throws {
        let (app, _) = try await launchSignedIn()
        openPeople("Cuenta y privacidad", in: app)
        let request = app.buttons["Solicitar eliminación de cuenta"]
        reveal(request, in: app)
        request.tap()
        app.buttons["Enviar solicitud"].tap()
        XCTAssertTrue(app.staticTexts["Borrado confirmado. Puedes cerrar la aplicación."].waitForExistence(timeout: 10))
        XCTAssertFalse(request.isEnabled)
    }
}
