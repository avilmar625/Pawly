import Foundation

/// Reports known field names only. Never include a field value in diagnostics.
struct PawlySetupReport {
    let firebaseFile: String
    let settingsFile: String
    let missing: [String]

    init(debug: Bool, info: [String: Any], firebase: [String: Any]?) {
        firebaseFile = debug ? "FirebaseDevelopment.plist" : "GoogleService-Info.plist"
        settingsFile = debug ? "Config.staging.local.xcconfig" : "Config.local.xcconfig"
        func value(_ raw: Any?) -> String {
            guard let text = raw as? String, !text.contains("$(") else { return "" }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let project = value(info["PawlyFirebaseProject"])
        let client = value(info["GIDClientID"])
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        var issues = [String]()
        let expected = debug ? "com.alexvilarrubla.pawly.dev" : "com.alexvilarrubla.pawly"
        if firebase == nil || value(firebase?["BUNDLE_ID"]) != expected || value(firebase?["GOOGLE_APP_ID"]).isEmpty
            || value(firebase?["API_KEY"]).isEmpty
        {
            issues.append(firebaseFile)
        }
        if project.isEmpty || (project == "pawly-83dca") == debug
            || (firebase != nil && project != value(firebase?["PROJECT_ID"]))
        {
            issues.append("PAWLY_FIREBASE_PROJECT_ID")
        }
        if client.isEmpty || (firebase != nil && value(firebase?["CLIENT_ID"]) != client) {
            issues.append("GOOGLE_CLIENT_ID")
        }
        let reversed = client.split(separator: ".").reversed().joined(separator: ".")
        if reversed.isEmpty || !schemes.contains(reversed)
            || (firebase != nil && value(firebase?["REVERSED_CLIENT_ID"]) != reversed)
        {
            issues.append("GOOGLE_REVERSED_CLIENT_ID")
        }
        let worker = debug ? "pawly-api-staging" : "pawly-api"
        if value(info["PAWLY_BACKEND_URL"]) != "https://\(worker).alexvilarrubla619.workers.dev" {
            issues.append("PAWLY_BACKEND_URL · " + worker)
        }
        if !debug && value(info["CLOUDINARY_CLOUD_NAME"]).isEmpty { issues.append("CLOUDINARY_CLOUD_NAME") }
        missing = issues
    }

    static var current: Self {
        #if DEBUG
            let debug = true
            let file = "FirebaseDevelopment"
        #else
            let debug = false
            let file = "GoogleService-Info"
        #endif
        let data = Bundle.main.url(forResource: file, withExtension: "plist").flatMap { try? Data(contentsOf: $0) }
        let plist = data
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        return Self(debug: debug, info: Bundle.main.infoDictionary ?? [:], firebase: plist)
    }
}
