import UIKit
import UserNotifications
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseMessaging

final class PawlyAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    private var authObservation: PawlyObservation?

    nonisolated private static let notificationPreferenceKey = "pawly.notificationsEnabled"
    nonisolated private static let registeredUIDKey = "pawly.push.registeredUID"
    nonisolated private static let registeredTokenKey = "pawly.push.registeredToken"

    nonisolated private static var remoteNotificationsAvailable: Bool {
        Bundle.main.object(forInfoDictionaryKey: "FirebaseMessagingAutoInitEnabled") as? Bool == true
    }

    nonisolated private static var notificationsEnabled: Bool {
        UserDefaults.standard.object(forKey: notificationPreferenceKey) as? Bool ?? true
    }

    nonisolated private static var pushNotificationsEnabled: Bool {
        remoteNotificationsAvailable && notificationsEnabled
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
            if PawlyApp.usesLocalEmulators { return true }
        #endif
        PawlyAppCheck.configureFirebase()

        UNUserNotificationCenter.current().delegate = self
        guard FirebaseApp.app() != nil else { return true }
        if Self.remoteNotificationsAvailable {
            Messaging.messaging().delegate = self
        }

        if Self.pushNotificationsEnabled {
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                guard settings.authorizationStatus == .authorized ||
                    settings.authorizationStatus == .provisional else { return }
                DispatchQueue.main.async {
                    application.registerForRemoteNotifications()
                }
            }
        }

        let handle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            self?.reconcilePushRegistration(for: user)
        }
        authObservation = PawlyObservation { Auth.auth().removeStateDidChangeListener(handle) }
        return true
    }

    private func reconcilePushRegistration(for user: User?) {
        let defaults = UserDefaults.standard
        let previousUID = defaults.string(forKey: Self.registeredUIDKey)
        let previousToken = defaults.string(forKey: Self.registeredTokenKey)

        if let previousUID, let previousToken,
           previousUID != user?.uid || !Self.pushNotificationsEnabled
        {
            Self.delete(token: previousToken, uid: previousUID)
        }

        guard let uid = user?.uid, Self.pushNotificationsEnabled else { return }
        Messaging.messaging().token { @Sendable token, error in
            Task { @MainActor in
                if let error {
                    print("Pawly FCM token refresh failed: \(error.localizedDescription)")
                    return
                }
                guard let token,
                      Auth.auth().currentUser?.uid == uid,
                      Self.pushNotificationsEnabled else { return }
                Self.save(token: token, uid: uid)
            }
        }
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        guard Self.pushNotificationsEnabled else { return }
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("Pawly APNs registration failed: \(error.localizedDescription)")
    }

    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        Task { @MainActor in
            guard Self.pushNotificationsEnabled,
                  let token = fcmToken,
                  let user = Auth.auth().currentUser else { return }
            Self.save(token: token, uid: user.uid)
        }
    }

    private static func save(token: String, uid: String) {
        let defaults = UserDefaults.standard
        let previousUID = defaults.string(forKey: registeredUIDKey)
        let previousToken = defaults.string(forKey: registeredTokenKey)

        if let previousUID, let previousToken,
           previousUID != uid || previousToken != token
        {
            delete(token: previousToken, uid: previousUID)
        }

        let tokenID = token.replacingOccurrences(of: "/", with: "_")
        Firestore.firestore()
            .collection("users").document(uid)
            .collection("fcmTokens").document(tokenID)
            .setData([
                "token": token,
                "platform": "ios",
                "updatedAt": FieldValue.serverTimestamp()
            ], merge: true) { error in
                if let error {
                    print("Pawly FCM token could not be saved: \(error.localizedDescription)")
                    return
                }
                Task { @MainActor in
                    let defaults = UserDefaults.standard
                    // The account or preference may have changed while the Firestore write was in flight.
                    guard Auth.auth().currentUser?.uid == uid, pushNotificationsEnabled else {
                        delete(token: token, uid: uid)
                        return
                    }
                    defaults.set(uid, forKey: registeredUIDKey)
                    defaults.set(token, forKey: registeredTokenKey)
                }
            }
    }

    private static func delete(token: String, uid: String) {
        let tokenID = token.replacingOccurrences(of: "/", with: "_")
        Firestore.firestore()
            .collection("users").document(uid)
            .collection("fcmTokens").document(tokenID)
            .delete { error in
                if let error {
                    print("Pawly FCM token cleanup failed: \(error.localizedDescription)")
                    return
                }
                let defaults = UserDefaults.standard
                // Do not erase a newer token that may have replaced this one meanwhile.
                if defaults.string(forKey: registeredUIDKey) == uid,
                   defaults.string(forKey: registeredTokenKey) == token
                {
                    defaults.removeObject(forKey: registeredUIDKey)
                    defaults.removeObject(forKey: registeredTokenKey)
                }
            }
    }

    @MainActor
    static func registerForRemoteNotifications() {
        guard pushNotificationsEnabled else { return }
        UIApplication.shared.registerForRemoteNotifications()

        guard let uid = Auth.auth().currentUser?.uid else { return }
        Messaging.messaging().token { @Sendable token, error in
            Task { @MainActor in
                guard let token,
                      error == nil,
                      Auth.auth().currentUser?.uid == uid,
                      pushNotificationsEnabled else { return }
                save(token: token, uid: uid)
            }
        }
    }

    @MainActor
    static func disableRemoteNotifications() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: notificationPreferenceKey)
        if remoteNotificationsAvailable {
            UIApplication.shared.unregisterForRemoteNotifications()
        }

        let uid = defaults.string(forKey: registeredUIDKey) ?? Auth.auth().currentUser?.uid
        let token = defaults.string(forKey: registeredTokenKey)
        if let uid, let token {
            // Keep the cached pair until Firestore confirms deletion so a later
            // app launch can retry cleanup after a transient network failure.
            delete(token: token, uid: uid)
        } else {
            defaults.removeObject(forKey: registeredUIDKey)
            defaults.removeObject(forKey: registeredTokenKey)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let isRemote = notification.request.trigger is UNPushNotificationTrigger
        guard Self.notificationsEnabled, !isRemote || Self.remoteNotificationsAvailable else {
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let fields = response.notification.request.content.userInfo
        let nested = fields["data"] as? [String: Any]
        let payload = ["type", "relatedId", "sourceEventId"].reduce(into: [String: String]()) { result, key in
            result[key] = (fields[key] as? String) ?? (nested?[key] as? String)
        }
        Task { @MainActor in
            PawlyPushRouter.shared.open(userInfo: payload)
        }
        completionHandler()
    }

    func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        PawlyGoogleSignIn.handle(url)
    }
}
