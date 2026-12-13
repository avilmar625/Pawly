import Foundation

@main enum SetupReportTests {
    static func main() {
        let debug = PawlySetupReport(debug: true, info: [:], firebase: nil)
        precondition(debug.missing.contains("FirebaseDevelopment.plist"))
        precondition(!debug.missing.contains("GoogleService-Info.plist"))
        precondition(debug.settingsFile == "Config.staging.local.xcconfig")
        precondition(debug.missing.contains("PAWLY_BACKEND_URL · pawly-api-staging"))
        let release = PawlySetupReport(debug: false, info: [:], firebase: nil)
        precondition(release.missing.contains("GoogleService-Info.plist"))
        precondition(!release.missing.contains("FirebaseDevelopment.plist"))

        let info: [String: Any] = [
            "PawlyFirebaseProject": "local-test", "GIDClientID": "fixture.apps.example",
            "CFBundleURLTypes": [["CFBundleURLSchemes": ["example.apps.fixture"]]],
            "CLOUDINARY_CLOUD_NAME": "fixture",
            "PAWLY_BACKEND_URL": "https://pawly-api-staging.alexvilarrubla619.workers.dev"
        ]
        var config = ["PROJECT_ID": "local-test", "GOOGLE_APP_ID": "app", "API_KEY": "private-fixture",
                      "BUNDLE_ID": "com.alexvilarrubla.pawly.dev", "CLIENT_ID": "fixture.apps.example",
                      "REVERSED_CLIENT_ID": "example.apps.fixture"]
        precondition(PawlySetupReport(debug: true, info: info, firebase: config).missing.isEmpty)
        config["CLIENT_ID"] = "wrong.private-fixture"
        config["PROJECT_ID"] = "pawly-83dca"
        let issues = PawlySetupReport(debug: true, info: info, firebase: config).missing
        precondition(issues.contains("PAWLY_FIREBASE_PROJECT_ID") && issues.contains("GOOGLE_CLIENT_ID"))
        precondition(!issues.joined().contains("private-fixture"))
        print("Debug and Release setup diagnostics passed")
    }
}
