import AuthenticationServices
import CryptoKit
import FirebaseAuth
import Security
import SwiftUI

@MainActor
final class PawlyAppleSignIn: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding
{
    static let shared = PawlyAppleSignIn()
    static var enabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "PawlyAppleLogin") as? String == "YES"
    }
    private var completion: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    private var controller: ASAuthorizationController?
    private var window: UIWindow?

    func authenticate(deleting user: User? = nil) async throws {
        guard completion == nil, let anchor = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })?.keyWindow
        else { throw CocoaError(.userCancelled) }
        var random = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else {
            throw URLError(.cannotDecodeContentData)
        }
        let nonce = Data(random).base64EncodedString()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email, .fullName]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let operation = ASAuthorizationController(authorizationRequests: [request])
        window = anchor
        controller = operation
        defer { controller = nil
            window = nil
        }
        operation.delegate = self
        operation.presentationContextProvider = self
        let result: ASAuthorizationAppleIDCredential = try await withCheckedThrowingContinuation { continuation in
            completion = continuation
            operation.performRequests()
        }
        guard let data = result.identityToken, let token = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        let credential = OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: result.fullName)
        if let user {
            guard user.providerData.contains(where: { $0.providerID == "apple.com" && $0.uid == result.user }),
                  let bytes = result.authorizationCode, let code = String(data: bytes, encoding: .utf8) else
            {
                throw PawlySessionError.recentSignIn
            }
            try await withCheckedThrowingContinuation { (pending: CheckedContinuation<Void, Error>) in
                user.reauthenticate(with: credential) { @Sendable result, error in
                    if let error { pending.resume(throwing: error) }
                    else if result != nil { pending.resume() }
                    else { pending.resume(throwing: PawlySessionError.recentSignIn) }
                }
            }
            try await Auth.auth().revokeToken(withAuthorizationCode: code)
        } else {
            let session = try await Auth.auth().signIn(with: credential)
            do {
                try await PawlyGoogleSignIn.ensureProfile(for: session.user, privateUsername: true)
            }
            catch {
                try? Auth.auth().signOut()
                throw error
            }
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        window ?? ASPresentationAnchor()
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            authorizationController(controller: controller, didCompleteWithError: URLError(.cannotDecodeContentData))
            return
        }
        completion?.resume(returning: credential)
        completion = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        completion?.resume(throwing: error)
        completion = nil
    }
}

struct PawlyAppleButton: UIViewRepresentable {
    let action: () -> Void
    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .continue, style: .black)
        button.cornerRadius = 12
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }
    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {}
}
