import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import XCTest
@testable import Pawly

final class PawlyPagingTests: XCTestCase {
    @MainActor func testSharedAndPrivateHistoryAndDiaryWithTiedSortKeys() async throws {
        guard PawlyApp.usesLocalEmulators, FirebaseApp.app()?.options.projectID == "demo-pawly" else {
            throw XCTSkip("Only the local Firebase emulator may run these fixtures")
        }
        let email = UUID().uuidString + "@example.test"
        let password = "local-fixture-123"
        let auth = Auth.auth()
        let uid = try await auth.createUser(withEmail: email, password: password).user.uid
        defer { try? auth.signOut() }
        func request(_ url: String, _ body: [String: Any]) async throws {
            var req = URLRequest(url: try XCTUnwrap(URL(string: url)))
            req.httpMethod = "POST"
            req.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (_, response) = try await URLSession.shared.data(for: req)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        }
        try await request("http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:update?key=local",
                          ["localId": uid, "emailVerified": true])
        try auth.signOut()
        _ = try await auth.signIn(withEmail: email, password: password)
        let store = PawlyPetStore()
        let pet = PawlyPet(id: "uma", name: "Uma", breed: "", age: "", description: "", photoURL: "", species: "Perro", isShared: true)
        let base = "projects/demo-pawly/databases/(default)/documents"
        let shared = base + "/sharedPets/" + uid + "_uma"
        let owned = base + "/users/" + uid + "/petCare/uma"
        var writes = [[String: Any]]()
        func seed(_ path: String, _ fields: [String: Any]) {
            writes.append(["update": ["name": path, "fields": fields]])
        }
        seed(shared, ["ownerUid": ["stringValue": uid], "petId": ["stringValue": "uma"]])
        seed(shared + "/members/" + uid, ["uid": ["stringValue": uid], "role": ["stringValue": "owner"]])
        for i in 1...7 {
            let fields = ["taskTitle": ["stringValue": "Walk"], "occurredAt": ["timestampValue": "2026-03-10T09:00:00Z"]]
            seed((i % 2 == 0 ? shared : owned) + "/careLogs/c\(i)", fields)
            if i == 2 { seed(owned + "/careLogs/c2", fields) }
            seed(shared + "/diary/d\(i)", ["position": ["integerValue": String(i / 2)], "text": ["stringValue": "Day \(i)"]])
        }
        try await request("http://127.0.0.1:8080/v1/" + base + ":commit", ["writes": writes])
        let logs = try await store.loadCareLogs(pet)
        let diary = try await store.loadDiary(pet)
        XCTAssertEqual(Set(logs.map(\.id)).count, 7)
        XCTAssertEqual(logs.count, 7)
        XCTAssertEqual(diary.count, 7)
    }
}
