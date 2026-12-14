import FirebaseAuth
import FirebaseCore
import XCTest
@testable import Pawly

final class PawlyPasswordResetTests: XCTestCase {
    private struct Mailbox: Decodable {
        struct Link: Decodable {
            let email: String
            let requestType: String
            let oobCode: String
        }

        let oobCodes: [Link]
    }

    @MainActor func testResetThenSignInPreservesAccount() async throws {
        guard PawlyApp.usesLocalEmulators, FirebaseApp.app()?.options.projectID == "demo-pawly" else {
            throw XCTSkip("Local Firebase emulators required")
        }
        let session = PawlySession()
        let name = "reset" + UUID().uuidString.prefix(8).lowercased()
        let email = name + "@example.test"
        let input = " " + email.uppercased() + " "
        let password = UUID().uuidString
        try await session.register(email: email, password: password, displayName: "Test", username: name)
        defer { try? session.signOut() }
        let uid = try XCTUnwrap(Auth.auth().currentUser?.uid)
        try session.signOut()
        try await session.signIn(email: input, password: password)
        XCTAssertEqual(Auth.auth().currentUser?.uid, uid)
        try session.signOut()
        try await session.resetPassword(email: input)
        XCTAssertNil(Auth.auth().currentUser)
        let endpoint = "http://127.0.0.1:9099/emulator/v1/projects/demo-pawly/oobCodes"
        let (data, _) = try await URLSession.shared.data(from: XCTUnwrap(URL(string: endpoint)))
        let mailbox = try JSONDecoder().decode(Mailbox.self, from: data)
        let reset = try XCTUnwrap(mailbox.oobCodes.first { $0.email == email && $0.requestType == "PASSWORD_RESET" })
        let replacement = UUID().uuidString
        try await Auth.auth().confirmPasswordReset(withCode: reset.oobCode, newPassword: replacement)
        try await session.signIn(email: email, password: replacement)
        XCTAssertEqual(Auth.auth().currentUser?.uid, uid)
    }
}
