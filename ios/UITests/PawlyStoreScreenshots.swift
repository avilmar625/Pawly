import XCTest
import UIKit

struct PawlyStoreFixture {
    let walk: String
    let meal: String
    let health: [String]
    let titles: [String]
    let stories: [String]

    init(_ code: String) {
        switch code {
        case "en":
            walk = "Morning walk"
            meal = "Dinner"
            health = ["Annual checkup", "Vaccination"]
            titles = ["A morning in the park", "Our first hike"]
            stories = ["We found a new path by the lake.", "We walked up to the lookout."]
        case "ca":
            walk = "Passeig del matí"
            meal = "Sopar"
            health = ["Revisió anual", "Vacunació"]
            titles = ["Un matí al parc", "La nostra primera excursió"]
            stories = ["Hem descobert un camí al costat del llac.", "Hem pujat fins al mirador."]
        case "de":
            walk = "Morgenspaziergang"
            meal = "Abendessen"
            health = ["Jahresuntersuchung", "Impfung"]
            titles = ["Ein Morgen im Park", "Unsere erste Wanderung"]
            stories = ["Wir haben einen neuen Weg am See entdeckt.", "Wir sind zum Aussichtspunkt gewandert."]
        case "fr":
            walk = "Promenade du matin"
            meal = "Dîner"
            health = ["Bilan annuel", "Vaccination"]
            titles = ["Un matin au parc", "Notre première randonnée"]
            stories = ["Nous avons découvert un sentier au bord du lac.", "Nous sommes montés au belvédère."]
        case "pt":
            walk = "Passeio da manhã"
            meal = "Jantar"
            health = ["Consulta anual", "Vacinação"]
            titles = ["Uma manhã no parque", "A nossa primeira caminhada"]
            stories = ["Descobrimos um trilho junto ao lago.", "Subimos até ao miradouro."]
        case "eu":
            walk = "Goizeko paseoa"
            meal = "Afaria"
            health = ["Urteko azterketa", "Txertaketa"]
            titles = ["Goiz bat parkean", "Gure lehen txangoa"]
            stories = ["Bide berri bat aurkitu dugu lakuaren ondoan.", "Begiratokiraino igo gara."]
        default:
            walk = "Paseo de la mañana"
            meal = "Cena"
            health = ["Revisión anual", "Vacunación"]
            titles = ["Una mañana en el parque", "Nuestra primera excursión"]
            stories = ["Descubrimos un sendero junto al lago.", "Subimos hasta el mirador."]
        }
    }
}

#if PAWLY_STORE_SCREENSHOTS
    extension PawlyPetNavigationUITests {
        @MainActor func testAppStore_es() async throws { try await captureStore("es") }
        @MainActor func testAppStore_en() async throws { try await captureStore("en") }
        @MainActor func testAppStore_ca() async throws { try await captureStore("ca") }
        @MainActor func testAppStore_de() async throws { try await captureStore("de") }
        @MainActor func testAppStore_eu() async throws { try await captureStore("eu") }
        @MainActor func testAppStore_fr() async throws { try await captureStore("fr") }
        @MainActor func testAppStore_pt() async throws { try await captureStore("pt") }

        @MainActor private func captureStore(_ code: String) async throws {
            let fixture = PawlyStoreFixture(code)
            XCUIDevice.shared.orientation = .portrait
            let (app, _) = try await launchSignedIn(verified: true, routines: true, storeLanguage: code)
            defer { app.terminate() }
            func snapshot(_ name: String, containing value: String) {
                let ready = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
                XCTAssertTrue(ready.waitForExistence(timeout: 12), name)
                if code == "en" && name == "01-today" {
                    XCTAssertTrue(app.staticTexts["2 care tasks left."].waitForExistence(timeout: 5))
                }
                XCTAssertFalse(app.buttons["home.sync.retry"].exists)
                XCTAssertFalse(app.buttons["home.sync.resend"].exists)
                if UIDevice.current.userInterfaceIdiom == .pad {
                    XCTAssertFalse(app.statusBars.firstMatch.exists, "The simulator date must be hidden")
                }
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "PawlyStore-" + code + "-" + name
                shot.lifetime = .keepAlways
                add(shot)
            }
            snapshot("01-today", containing: fixture.meal)
            app.buttons["pet.section.3"].tap()
            XCTAssertTrue(app.staticTexts["agenda.day.title"].waitForExistence(timeout: 10))
            snapshot("02-calendar", containing: fixture.health[0])
            app.buttons["pet.section.1"].tap()
            snapshot("03-health", containing: fixture.health[0])
            app.buttons["pet.section.2"].tap()
            snapshot("04-diary", containing: fixture.stories[0])
        }
    }
#endif
