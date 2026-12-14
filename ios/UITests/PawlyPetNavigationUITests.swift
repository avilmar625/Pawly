import UIKit
import XCTest

final class PawlyPetNavigationUITests: XCTestCase {
    @MainActor private func send(to url: URL, method: String, body: [String: Any],
                                 token: String? = nil) async throws -> [String: Any]
    {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode),
              let result = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else
        {
            throw NSError(domain: "Pawly.localFixture", code: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return result
    }

    @MainActor private func seedDetails(_ root: URL, fixture: PawlyStoreFixture, mixedMedia: Bool) async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for index in 0 ... 1 {
            let when = Calendar.current.date(byAdding: .day, value: -index, to: Date()) ?? Date()
            _ = try await send(to: root.appendingPathComponent("passport/entry" + String(index)),
                               method: "PATCH", body: ["fields": [
                                   "title": ["stringValue": fixture.health[index]],
                                   "type": ["stringValue": index == 0 ? "Revisión" : "Vacuna"],
                                   "date": ["stringValue": formatter.string(from: when)],
                                   "clinic": ["stringValue": "Canis"]
                               ]], token: "owner")
            var entry: [String: Any] = [
                "title": fixture.titles[index],
                "text": fixture.stories[index],
                "category": "Paseos",
                "date": Int64(when.timeIntervalSince1970 * 1000)
            ]
            if mixedMedia && index == 0 {
                entry["photos"] = ["https://example.invalid/diary.jpg"]
                entry["videoUrls"] = ["https://example.invalid/diary.mp4"]
                entry["mediaOrder"] = [0, 1]
            }
            let data = try JSONSerialization.data(withJSONObject: entry)
            let stamp = ISO8601DateFormatter().string(from: when)
            _ = try await send(to: root.appendingPathComponent("diary/story" + String(index)),
                               method: "PATCH", body: ["fields": [
                                   "text": ["stringValue": String(decoding: data, as: UTF8.self)],
                                   "position": ["integerValue": String(2 - index)],
                                   "updatedAt": ["timestampValue": stamp]
                               ]], token: "owner")
            _ = try await send(to: root.appendingPathComponent("gallery/image" + String(index)),
                               method: "PATCH", body: ["fields": [
                                   "url": ["stringValue": "https://example.invalid/photo" + String(index) + ".jpg"],
                                   "kind": ["stringValue": "photo"], "createdAt": ["timestampValue": stamp]
                               ]], token: "owner")
        }
    }

    @MainActor func launchSignedIn(
        large: Bool = false,
        verified: Bool = false,
        chat: Bool = false,
        empty: Bool = false,
        routines: Bool = false,
        fixtures: Bool = false,
        storeLanguage: String? = nil
    ) async throws -> (XCUIApplication, XCUIElement) {
        continueAfterFailure = false
        let email = "ui-\(UUID().uuidString)@example.test"
        let password = "local-fixture-123"
        let signup = URL(string: "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=local")!
        let account = try await send(
            to: signup,
            method: "POST",
            body: ["email": email, "password": password, "returnSecureToken": true]
        )
        let uid = try XCTUnwrap(account["localId"] as? String)
        let profile =
            URL(string: "http://127.0.0.1:8080/v1/projects/demo-pawly/databases/(default)/documents/users/" + uid)!
        if verified {
            let update =
                URL(string: "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:update?key=local")!
            _ = try await send(
                to: update,
                method: "POST",
                body: ["localId": uid, "emailVerified": true],
                token: "owner"
            )
        }
        if chat {
            let conversation = profile.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("conversations/" + uid + "_other")
            _ = try await send(to: conversation, method: "PATCH", body: ["fields": [
                "participants": ["arrayValue": ["values": [["stringValue": uid], ["stringValue": "other"]]]],
                "participantNames": ["mapValue": ["fields": ["other": ["stringValue": "Ada"]]]],
                "lastMessage": ["stringValue": "Hola"]
            ]], token: "owner")
        }
        let pets = (empty ? [] : ["Uma", "Nora"]).map { name in
            ["mapValue": ["fields": ["id": ["stringValue": name], "name": ["stringValue": name]]]]
        }
        _ = try await send(to: profile, method: "PATCH", body: ["fields": [
            "uid": ["stringValue": uid], "username": ["stringValue": "tester"],
            "usernameLower": ["stringValue": "tester"],
            "displayName": ["stringValue": "Tester"], "photoUrl": ["stringValue": ""],
            "isPublic": ["booleanValue": false],
            "dogProfiles": ["arrayValue": ["values": pets]]
        ]], token: "owner")
        let fixture = PawlyStoreFixture(storeLanguage ?? "es")
        if large || routines {
            for name in ["Uma", "Nora"] {
                var root = profile.appendingPathComponent("petCare/" + name)
                if routines {
                    let identifier = uid + "_" + name
                    root = profile.deletingLastPathComponent().deletingLastPathComponent()
                        .appendingPathComponent("sharedPets/" + identifier)
                    _ = try await send(to: root, method: "PATCH", body: ["fields": [
                        "id": ["stringValue": identifier], "petId": ["stringValue": name],
                        "ownerUid": ["stringValue": uid], "name": ["stringValue": name]
                    ]], token: "owner")
                    _ = try await send(
                        to: root.appendingPathComponent("members/" + uid),
                        method: "PATCH",
                        body: ["fields": [
                            "uid": ["stringValue": uid], "role": ["stringValue": "owner"]
                        ]],
                        token: "owner"
                    )
                    _ = try await send(
                        to: root.appendingPathComponent("profile/current"),
                        method: "PATCH",
                        body: ["fields": [
                            "petId": ["stringValue": name], "name": ["stringValue": name]
                        ]],
                        token: "owner"
                    )
                }
                let routine = root.appendingPathComponent("tasks/walk")
                _ = try await send(to: routine, method: "PATCH", body: ["fields": [
                    "title": ["stringValue": fixture.walk], "time": ["stringValue": "09:00"],
                    "action": ["stringValue": "Paseo"], "frequency": ["stringValue": "Diaria"]
                ]], token: "owner")
                if routines {
                    try await seedDetails(root, fixture: fixture, mixedMedia: fixtures)
                    let meal = root.appendingPathComponent("tasks/meal")
                    _ = try await send(to: meal, method: "PATCH", body: ["fields": [
                        "title": ["stringValue": fixture.meal], "time": ["stringValue": "20:00"],
                        "action": ["stringValue": "Comida"], "frequency": ["stringValue": "Diaria"]
                    ]], token: "owner")
                }
            }
        }
        let app = XCUIApplication()
        app.launchArguments = ["-PawlyLocalEmulators", "-PawlyResetTestSession"]
        app.launch()
        let emailField = app.textFields["auth.envelope"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 15))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["auth.password"]
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["auth.submit"].tap()
        let header = app.buttons["pet.selection"]
        XCTAssertTrue(header.waitForExistence(timeout: 20))
        // Reopen the authenticated session to test persistence and dismiss the OS credential sheet.
        app.terminate()
        app.launchArguments = ["-PawlyLocalEmulators"]
        if let storeLanguage {
            if UIDevice.current.userInterfaceIdiom == .pad {
                app.launchArguments.append("-PawlyHideStoreDate")
            }
            app.launchArguments += [
                "-pawly.language",
                storeLanguage,
                "-AppleLanguages",
                "(" + storeLanguage + ")",
                "-AppleLocale",
                storeLanguage
            ]
        }
        if fixtures { app.launchArguments.append("-PawlyFixtureFiles") }
        if large {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
                "-pawly.language",
                "es"
            ]
        }
        app.launch()
        // A new launch creates a new accessibility tree. Match the loaded profile in one snapshot.
        let selection = app.buttons.matching(identifier: "pet.selection")
        let ready = empty ? selection.firstMatch : selection.matching(
            NSPredicate(format: "value == %@ OR value == %@", "Uma", "Nora")
        ).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 30), "Expected pet selector after restoring the session")
        let restoredHeader = selection.firstMatch
        return (app, restoredHeader)
    }

    @MainActor func testMainNavigationAdaptsToDevice() async throws {
        let (app, header) = try await launchSignedIn()
        // This account has not verified its email. All three reads fail for the same reason.
        let notices = app.descendants(matching: .any).matching(identifier: "home.sync.error")
        XCTAssertTrue(notices.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(notices.count, 1)
        XCTAssertFalse(app.buttons["home.sync.retry"].exists)
        XCTAssertTrue(app.buttons["home.sync.resend"].exists)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.descendants(matching: .any)
            let community = sidebar["sidebar.community"].firstMatch
            XCTAssertTrue(community.waitForExistence(timeout: 5))
            XCTAssertLessThanOrEqual(community.frame.maxX, header.frame.minX)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Pawly-iPad-Hoy"
            shot.lifetime = .keepAlways
            add(shot)
            community.tap()
            XCTAssertTrue(app.buttons["community.inbox"].waitForExistence(timeout: 8))
            sidebar["sidebar.explore"].firstMatch.tap()
            XCTAssertTrue(app.buttons["explore.map"].waitForExistence(timeout: 8))
            sidebar["sidebar.more"].firstMatch.tap()
            let people = app.buttons["more.people"]
            XCTAssertTrue(people.waitForExistence(timeout: 8))
            people.tap()
            XCTAssertTrue(app.buttons["more.lostPet"].waitForExistence(timeout: 8))
            sidebar["sidebar.pet"].firstMatch.tap()
        } else {
            XCTAssertFalse(app.descendants(matching: .any)["sidebar.community"].firstMatch.exists)
            let tabs = app.tabBars.buttons
            XCTAssertEqual(tabs.count, 4)
            tabs.element(boundBy: 1).tap()
            XCTAssertTrue(app.buttons["community.inbox"].waitForExistence(timeout: 8))
            tabs.element(boundBy: 0).tap()
        }
        XCTAssertTrue(header.waitForExistence(timeout: 8))
    }

    @MainActor func testLostMapAcceptsCoordinatesWithoutAddressOrLocationPermission() async throws {
        let (app, _) = try await launchSignedIn()
        app.tabBars.buttons.element(boundBy: 3).tap()
        let lost = app.buttons["more.lostPet"]
        let people = app.buttons["more.people"]
        for _ in 0 ..< 4 where !people.isHittable { app.swipeUp() }
        XCTAssertTrue(people.isHittable)
        people.tap()
        for _ in 0 ..< 4 where !lost.isHittable { app.swipeUp() }
        XCTAssertTrue(lost.isHittable)
        lost.tap()
        let area = app.buttons["lost.selectArea"]
        for _ in 0 ..< 4 where !area.isHittable { app.swipeUp() }
        XCTAssertTrue(area.isHittable)
        area.tap()
        let address = app.textFields["map.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText("41.3874, 2.1686\n")
        let confirm = app.buttons["map.confirm"]
        let valid = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true AND isHittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [valid], timeout: 8), .completed)
        confirm.tap()
        let rounded = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "41.39, 2.17"),
            object: area
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rounded], timeout: 6), .completed)
    }

    @MainActor func testSwitchPetInCalendarAndChangeLanguageWithoutLosingSelection() async throws {
        let (app, header) = try await launchSignedIn()
        let target = header.value as? String == "Nora" ? "Uma" : "Nora"
        let agenda = app.buttons["pet.section.3"]
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: agenda)
        guard await XCTWaiter.fulfillment(of: [hittable], timeout: 10) == .completed else {
            XCTFail("Agenda is not accessible after restoring the session. " + app.debugDescription)
            return
        }
        agenda.tap()
        let nextMonth = app.buttons["calendar.nextMonth"]
        XCTAssertTrue(nextMonth.waitForExistence(timeout: 10), app.debugDescription)
        nextMonth.tap()
        let previousMonth = app.buttons["calendar.previousMonth"]
        XCTAssertTrue(previousMonth.isHittable)
        previousMonth.tap()
        header.tap()
        app.buttons[target].tap()
        XCTAssertEqual(header.value as? String, target)
        app.buttons["pet.settings"].tap()
        app.buttons["settings.language"].tap()
        app.buttons["English"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["settings.close"].tap()
        XCTAssertEqual(header.value as? String, target)
        XCTAssertTrue(
            nextMonth.waitForExistence(timeout: 6),
            "The calendar must remain visible after changing language"
        )
        XCTAssertTrue(app.buttons["pet.section.1"].label.contains("Health"))
    }

    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Pawly-AX5-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testMaximumTextCanScrollPastFloatingTabBar() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        let bar = app.tabBars.firstMatch
        let scroll = app.scrollViews["home.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        capture("Barra", app)
        XCTAssertLessThanOrEqual(scroll.frame.maxY, bar.frame.minY + 1)
        let calendar = app.buttons["home.calendar.large"]
        for _ in 0 ..< 6 where !calendar.isHittable || calendar.frame.maxY > bar.frame.minY {
            scroll.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(calendar.isHittable)
        XCTAssertLessThanOrEqual(calendar.frame.maxY, bar.frame.minY + 1)
        capture("BarraCalendario", app)
        calendar.tap()
        XCTAssertTrue(app.buttons["calendar.nextMonth"].waitForExistence(timeout: 10))
    }

    @MainActor func testUnverifiedAccountCanResendOnceInsteadOfRetryingReads() async throws {
        let (app, _) = try await launchSignedIn()
        let resend = app.buttons["home.sync.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.sync.retry"].exists)
        for _ in 0 ..< 5 where !resend.isHittable { app.swipeUp() }
        resend.tap()
        XCTAssertTrue(app.staticTexts["home.sync.sent"].waitForExistence(timeout: 10))
        XCTAssertFalse(resend.isEnabled)
        XCTAssertFalse(app.buttons["home.sync.retry"].exists)
    }

    @MainActor func testDailyListAndAgendaDetailOnWidePad() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires a wide iPad window") }
        let (app, _) = try await launchSignedIn(verified: true, routines: true)
        let list = app.scrollViews["home.list"]
        let detail = app.scrollViews["home.detail"]
        XCTAssertTrue(list.waitForExistence(timeout: 8))
        XCTAssertTrue(detail.exists)
        XCTAssertLessThanOrEqual(list.frame.maxX, detail.frame.minX)
        let meal = app.buttons["home.select.meal"]
        XCTAssertTrue(meal.waitForExistence(timeout: 10))
        if !meal.isHittable { list.swipeUp() }
        meal.tap()
        XCTAssertEqual(app.staticTexts["home.detail.title"].label, "Cena")
        capture("TabletHoy", app)
        app.buttons["pet.section.3"].tap()
        let title = app.staticTexts["agenda.day.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        let days = app.buttons.matching(identifier: "calendar.day")
        let day = days.element(boundBy: 0)
        XCTAssertLessThan(day.frame.maxX, title.frame.minX)
        let today = days.element(boundBy: Calendar.current.component(.day, from: Date()) - 1)
        XCTAssertTrue(today.isSelected)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Cena")).firstMatch
            .waitForExistence(timeout: 8))
        capture("TabletAgenda", app)
        let old = title.label
        days.element(boundBy: day.isSelected ? 1 : 0).tap()
        XCTAssertNotEqual(title.label, old)
        app.buttons["pet.section.1"].tap()
        let vaccine = app.buttons["health.select.entry1"]
        XCTAssertTrue(vaccine.waitForExistence(timeout: 10))
        vaccine.tap()
        let detailTitle = app.staticTexts["health.detail.title"]
        XCTAssertEqual(detailTitle.label, "Vacunación")
        XCTAssertLessThan(vaccine.frame.maxX, detailTitle.frame.minX)
        capture("TabletSalud", app)
        app.buttons["pet.section.2"].tap()
        let memory = app.buttons["diary.select.story1"]
        XCTAssertTrue(memory.waitForExistence(timeout: 10))
        memory.tap()
        let note = app.staticTexts["Subimos hasta el mirador."]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertLessThan(memory.frame.maxX, note.frame.minX)
        capture("TabletDiario", app)
        app.buttons["pet.section.4"].tap()
        let tile = app.buttons.matching(identifier: "gallery.select").element(boundBy: 1)
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        let stamp = app.staticTexts["gallery.date"]
        XCTAssertTrue(stamp.waitForExistence(timeout: 5))
        let previous = stamp.label
        tile.tap()
        XCTAssertNotEqual(stamp.label, previous)
        let open = app.buttons["gallery.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertLessThan(tile.frame.maxX, open.frame.minX)
    }

    @MainActor func testLargeTypeToday() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        let calendar = app.buttons["home.calendar.large"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 10))
        XCTAssertFalse(calendar.label.isEmpty)
        capture("Hoy", app)
        for _ in 0 ..< 8 where !calendar.isHittable { app.swipeUp() }
        XCTAssertTrue(calendar.isHittable)
        calendar.tap()
        XCTAssertTrue(app.buttons["calendar.nextMonth"].waitForExistence(timeout: 10))
    }

    @MainActor func testLargeTypeAgenda() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        app.buttons["pet.sections.menu"].tap()
        app.buttons["pet.section.3"].tap()
        let next = app.buttons["calendar.nextMonth"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertFalse(next.label.isEmpty)
        capture("Agenda", app)
        next.tap()
        let previous = app.buttons["calendar.previousMonth"]
        XCTAssertTrue(previous.isHittable)
        previous.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "calendar.day.large").firstMatch.exists)
    }

    @MainActor func testLargeTypePetSelection() async throws {
        let (app, header) = try await launchSignedIn(large: true)
        let old = try XCTUnwrap(header.value as? String)
        header.tap()
        let other = old == "Uma" ? "Nora" : "Uma"
        app.buttons[other].tap()
        XCTAssertEqual(header.value as? String, other)
        app.buttons["pet.sections.menu"].tap()
        app.buttons["pet.section.1"].tap()
        XCTAssertTrue(app.buttons["pet.share"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["pet.share"].label.isEmpty)
    }

    @MainActor func testLargeTypeCommunity() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        app.tabBars.buttons.element(boundBy: 1).tap()
        let inbox = app.buttons["community.inbox.large"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        XCTAssertFalse(inbox.label.isEmpty)
        capture("Comunidad", app)
        inbox.tap()
        let compose = app.buttons["chat.new"]
        XCTAssertTrue(compose.waitForExistence(timeout: 8))
        XCTAssertFalse(compose.label.isEmpty)
        compose.tap()
        XCTAssertTrue(app.navigationBars["Nuevo mensaje"].waitForExistence(timeout: 8))
    }

    @MainActor func testLargeTypeExplore() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        app.tabBars.buttons.element(boundBy: 2).tap()
        let sections = app.scrollViews["explore.sections.large"]
        XCTAssertTrue(sections.waitForExistence(timeout: 10))
        capture("Explorar", app)
        let search = app.buttons["explore.section.1"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertFalse(search.label.isEmpty)
        if !search.isHittable { sections.swipeLeft() }
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.textFields["explore.area"].waitForExistence(timeout: 6))
        XCTAssertTrue(search.isSelected)
        let map = app.buttons["explore.map"]
        XCTAssertTrue(map.isHittable)
        XCTAssertFalse(map.label.isEmpty)
        map.tap()
        XCTAssertTrue(app.buttons["map.layers"].waitForExistence(timeout: 8))
    }

    @MainActor func testLargeTypeSettingsInDarkMode() async throws {
        let (app, _) = try await launchSignedIn(large: true)
        app.buttons["pet.settings"].tap()
        let dark = app.switches["settings.darkMode"].firstMatch
        XCTAssertTrue(dark.waitForExistence(timeout: 8))
        if (dark.value as? String) != "1" {
            dark.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: dark)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 4), .completed)
        let ocean = app.buttons["settings.accent.large.ocean"]
        for _ in 0 ..< 4 where !ocean.isHittable { app.swipeUp() }
        XCTAssertTrue(ocean.isHittable)
        ocean.tap()
        XCTAssertTrue(ocean.isSelected)
        XCTAssertFalse(ocean.label.isEmpty)
        // The modal form must adopt the setting immediately, including its native list background.
        let shot = app.screenshot().image
        let image = try XCTUnwrap(shot.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertLessThan(pixel.prefix(3).map(Int.init).reduce(0, +) / 3, 125)
        capture("Ajustes", app)
        let language = app.buttons["settings.language"]
        for _ in 0 ..< 6 where !language.isHittable { app.swipeUp() }
        XCTAssertTrue(language.isHittable)
    }

}
