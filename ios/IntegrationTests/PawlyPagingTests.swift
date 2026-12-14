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
        let pet = PawlyPet(
            id: "uma",
            name: "Uma",
            breed: "",
            age: "",
            description: "",
            photoURL: "",
            species: "Perro",
            isShared: true
        )
        let base = "projects/demo-pawly/databases/(default)/documents"
        let shared = base + "/sharedPets/" + uid + "_uma"
        let owned = base + "/users/" + uid + "/petCare/uma"
        var writes = [[String: Any]]()
        func seed(_ path: String, _ fields: [String: Any]) {
            writes.append(["update": ["name": path, "fields": fields]])
        }
        seed(shared, ["ownerUid": ["stringValue": uid], "petId": ["stringValue": "uma"]])
        seed(shared + "/members/" + uid, ["uid": ["stringValue": uid], "role": ["stringValue": "owner"]])
        for i in 1 ... 7 {
            let fields = [
                "taskTitle": ["stringValue": "Walk"],
                "occurredAt": ["timestampValue": "2026-03-10T09:00:00Z"]
            ]
            seed((i % 2 == 0 ? shared : owned) + "/careLogs/c\(i)", fields)
            if i == 2 { seed(owned + "/careLogs/c2", fields) }
            seed(
                shared + "/diary/d\(i)",
                ["position": ["integerValue": String(i / 2)], "text": ["stringValue": "Day \(i)"]]
            )
        }
        try await request("http://127.0.0.1:8080/v1/" + base + ":commit", ["writes": writes])
        let logs = try await store.loadCareLogs(pet)
        let diary = try await store.loadDiary(pet)
        XCTAssertEqual(Set(logs.map(\.id)).count, 7)
        XCTAssertEqual(logs.count, 7)
        XCTAssertEqual(diary.count, 7)
        var careCursor: PawlyPetStore.CareCursor?
        var diaryCursor: PawlyPetStore.DiaryCursor?
        var careIDs = [String]()
        var diaryIDs = [String]()
        for index in 0 ..< 4 {
            let care = try await store.carePage(pet, after: careCursor, limit: 2)
            let memories = try await store.diaryPage(pet, after: diaryCursor, limit: 2)
            careIDs += care.rows.map(\.id)
            diaryIDs += memories.rows.map(\.id)
            careCursor = care.next
            diaryCursor = memories.next
            XCTAssertEqual(careCursor == nil, index == 3)
            XCTAssertEqual(diaryCursor == nil, index == 3)
        }
        XCTAssertEqual(careIDs, (1 ... 7).reversed().map { "c" + String($0) })
        XCTAssertEqual(diaryIDs, (1 ... 7).reversed().map { "d" + String($0) })
        // Android stores position zero for every entry, even when iOS entries already exist.
        writes = []
        for i in 1 ... 7 {
            seed(shared + "/diary/d\(i)", [
                "position": ["integerValue": String(i)],
                "text": ["stringValue": "Day \(i)"],
                "updatedAt": ["timestampValue": "2026-03-10T09:00:0\(i)Z"]
            ])
        }
        seed(shared + "/diary/android", [
            "position": ["integerValue": "0"], "text": ["stringValue": "Latest"],
            "updatedAt": ["timestampValue": "2026-03-11T09:00:00Z"]
        ])
        try await request("http://127.0.0.1:8080/v1/" + base + ":commit", ["writes": writes])
        let first = try await store.diaryPage(pet, limit: 2)
        XCTAssertEqual(first.rows.map(\.id), ["android", "d7"])
        let second = try await store.diaryPage(pet, after: first.next, limit: 2)
        XCTAssertEqual(second.rows.map(\.id), ["d6", "d5"])
        let draftID = UUID()
        let raw = #"{"title":"Test","videoUrls":["https://example.invalid/clip.mp4"]}"#
        try await store.addDiaryEntry(raw, pet: pet, draftID: draftID)
        try await store.addDiaryEntry(raw, pet: pet, draftID: draftID)
        let saved = try await store.diaryPage(pet, limit: 30)
        XCTAssertEqual(saved.rows.count, 9)
        XCTAssertEqual(saved.rows.first?.id, "entry_\(draftID.uuidString)")
        XCTAssertEqual(saved.rows.first?.videoURLs, ["https://example.invalid/clip.mp4"])
    }
}
