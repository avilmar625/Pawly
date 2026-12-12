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
        let token = try await AppCheck.appCheck().token(forcingRefresh: false)
        request.setValue(token.token, forHTTPHeaderField: "X-Firebase-AppCheck")
    }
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
