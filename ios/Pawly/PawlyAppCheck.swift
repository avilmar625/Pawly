import FirebaseAppCheck
import FirebaseCore
import Foundation

enum PawlyAppCheck {
    static func configureFirebase() {
        guard FirebaseApp.app() == nil else { return }
        #if DEBUG
            let config = "FirebaseDevelopment"
            AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
            let config = "GoogleService-Info"
            AppCheck.setAppCheckProviderFactory(AppAttestProviderFactory())
        #endif
        guard let path = Bundle.main.path(forResource: config, ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path) else { return }
        FirebaseApp.configure(options: options)
    }

    static func attach(to request: inout URLRequest) async throws {
        #if DEBUG && targetEnvironment(simulator)
            if await PawlyApp.usesLocalEmulators { return }
        #endif
        do {
            let token = try await AppCheck.appCheck().token(forcingRefresh: false)
            request.setValue(token.token, forHTTPHeaderField: "X-Firebase-AppCheck")
        } catch {
            try Task.checkCancellation()
            #if DEBUG
                // The staging Worker decides whether a missing proof is allowed in monitor mode.
                // Keep Firebase authentication and rate limits on every request.
                if allowsMonitoring(request.url, project: FirebaseApp.app()?.options.projectID) { return }
            #endif
            throw error
        }
    }

    #if DEBUG
        static func allowsMonitoring(_ url: URL?, project: String?) -> Bool {
            guard project == "pawly-staging-avilmar625", let url else { return false }
            return url.scheme == "https" && url.host == "pawly-api-staging.alexvilarrubla619.workers.dev"
                && url.user == nil && url.password == nil && url.port == nil
        }
    #endif
}

#if DEBUG && targetEnvironment(simulator)
    final class PawlyDemoAppCheck: NSObject, AppCheckProviderFactory, AppCheckProvider {
        func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
            app.options.projectID == "demo-pawly" ? self : nil
        }
        func getToken(completion handler: @escaping (AppCheckToken?, Error?) -> Void) {
            handler(AppCheckToken(token: "local-emulator-only", expirationDate: Date().addingTimeInterval(3600)), nil)
        }
    }
#endif
