// iOS parity build checkpoint for the expanded native feature set.
import SwiftUI
import FirebaseCore
#if DEBUG && targetEnvironment(simulator)
    import FirebaseAuth
    import FirebaseAppCheck
    import FirebaseFirestore
#endif

@main
struct PawlyApp: App {
    @UIApplicationDelegateAdaptor(PawlyAppDelegate.self) private var appDelegate
    @StateObject private var session: PawlySession

    init() {
        #if DEBUG && targetEnvironment(simulator)
            if Self.usesLocalEmulators {
                let options = FirebaseOptions(
                    googleAppID: "1:100000000000:ios:0123456789abcdef",
                    gcmSenderID: "100000000000"
                )
                options.projectID = "demo-pawly"
                // Firebase Installations validates the shape before Auth selects its loopback endpoint.
                options.apiKey = "A" + String(repeating: "0", count: 38)
                AppCheck.setAppCheckProviderFactory(PawlyDemoAppCheck())
                FirebaseApp.configure(options: options)
                Auth.auth().useEmulator(withHost: "127.0.0.1", port: 9099)
                if ProcessInfo.processInfo.arguments.contains("-PawlyResetTestSession") {
                    try? Auth.auth().signOut()
                    UserDefaults.standard.set("es", forKey: "pawly.language")
                }
                let database = Firestore.firestore()
                let settings = database.settings
                settings.host = "127.0.0.1:8080"
                settings.isSSLEnabled = false
                settings.cacheSettings = MemoryCacheSettings()
                database.settings = settings
            }
        #endif
        PawlyAppCheck.configureFirebase()
        _session = StateObject(wrappedValue: PawlySession())
    }

    #if DEBUG && targetEnvironment(simulator)
        static var usesFixtureFiles: Bool {
            usesLocalEmulators && ProcessInfo.processInfo.arguments.contains("-PawlyFixtureFiles")
        }

        static var usesLocalEmulators: Bool {
            ProcessInfo.processInfo.arguments.contains("-PawlyLocalEmulators")
        }
    #endif

    var body: some Scene {
        // SwiftUI can invoke the lazy window builder on AsyncRenderer.
        // Read the session on MainActor and only return the prepared view there.
        let root = PawlyWindowRoot(session: session)
        WindowGroup { @Sendable in root }
    }
}

private struct PawlyWindowRoot: View {
    @ObservedObject var session: PawlySession
    @AppStorage("pawly.darkMode") private var darkMode = false
    @AppStorage("pawly.accent") private var accent = "forest"
    @AppStorage("pawly.language") private var language = "es"

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: language)
        return calendar
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !session.firebaseConfigured {
                FirebaseSetupView()
            } else if session.isLoading {
                LoadingView()
            } else if let user = session.user {
                PawlyTabView().id(user.uid)
                    .environmentObject(session)
            } else {
                AuthenticationView()
                    .environmentObject(session)
            }
        }
        .environment(\.locale, Locale(identifier: language))
        .environment(\.calendar, calendar)
        .transaction { @Sendable [reduceMotion] transaction in
            if reduceMotion { transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        // The system date uses the simulator's language, independently of the app.
        .statusBarHidden(PawlyApp.usesLocalEmulators && ProcessInfo.processInfo.arguments
            .contains("-PawlyHideStoreDate"))
        #endif
            .preferredColorScheme(darkMode ? .dark : .light)
            .tint(PawlyColors.accentColor(accent))
            .environment(\.colorScheme, darkMode ? .dark : .light)
    }
}

struct LoadingView: View {
    var body: some View {
        ZStack {
            PawlyColors.canvas.ignoresSafeArea()
            VStack(spacing: 14) {
                PawlyLogo()
                ProgressView().tint(PawlyColors.primary)
            }
        }
    }
}

struct FirebaseSetupView: View {
    private let report = PawlySetupReport.current
    private let guide = "https://github.com/avilmar625/Pawly/blob/codex/ios-probar-en-iphone/docs/IOS_PROBAR_EN_IPHONE.md"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PawlyLogo().frame(maxWidth: .infinity)
                Text("Conecta Pawly con Firebase")
                    .font(.title2.bold()).foregroundStyle(PawlyColors.ink)
                Label("Configuración pendiente", systemImage: "wrench.and.screwdriver")
                    .font(.headline).foregroundStyle(PawlyColors.primary)
                Text(verbatim: "ios/" + report.settingsFile).font(.subheadline.bold())
                ForEach(report.missing.isEmpty ? [report.firebaseFile] : report.missing, id: \.self) { issue in
                    Label {
                        Text(verbatim: issue).font(.callout.monospaced())
                    } icon: { Image(systemName: "exclamationmark.circle") }
                }
                if let url = URL(string: guide) {
                    Link(destination: url) {
                        Label("setup.guide", systemImage: "book")
                    }
                    .padding(.vertical, 8)
                }
            }
            .foregroundStyle(PawlyColors.ink)
            .padding(22)
            .pawlyCard()
            .padding(18)
        }
        .background(PawlyColors.canvas.ignoresSafeArea())
    }
}
