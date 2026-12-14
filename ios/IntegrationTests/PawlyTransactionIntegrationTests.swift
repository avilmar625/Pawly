import XCTest
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
@testable import Pawly

final class PawlyTransactionIntegrationTests: XCTestCase {
    @MainActor private func register() async throws -> String {
        guard FirebaseApp.app()?.options.projectID == "demo-pawly", PawlyApp.usesLocalEmulators else {
            throw XCTSkip("Requires the local Auth and Firestore emulators")
        }
        let name = "tx" + UUID().uuidString.prefix(8).lowercased()
        try await PawlySession().register(email: name + "@example.test", password: UUID().uuidString,
                                          displayName: "Fixture", username: name)
        return try XCTUnwrap(Auth.auth().currentUser?.uid)
    }

    @MainActor func testProfileMutationsPreserveOtherPetsAcrossTransactionRetries() async throws {
        let uid = try await register()
        defer { try? Auth.auth().signOut() }
        let store = FirestorePetRepository()
        let first = PawlyPet(
            id: "one",
            name: "Uma",
            breed: "",
            age: "",
            description: "",
            photoURL: "",
            species: "Perro"
        )
        let second = PawlyPet(
            id: "two",
            name: "Nora",
            breed: "",
            age: "",
            description: "",
            photoURL: "",
            species: "Perro"
        )
        async let insertFirst: Void = store.insert(first)
        async let insertSecond: Void = store.insert(second)
        _ = try await (insertFirst, insertSecond)
        let both = try await store.loadProfiles(uid: uid)
        XCTAssertEqual(Set(both.map(\.id)), ["one", "two"])
        var renamed = first
        renamed.name = "Luna"
        try await store.update(renamed)
        try await store.delete(second)
        let remaining = try await store.loadProfiles(uid: uid)
        XCTAssertEqual(remaining, [renamed])
    }

    private static func refreshVerifiedSession() async throws {
        let user = try XCTUnwrap(Auth.auth().currentUser)
        try await user.reload()
        _ = try await user.getIDToken(forcingRefresh: true)
    }

    @MainActor private func verifyInEmulator(_ uid: String) async throws {
        let endpoint = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:update?key=local"
        var request = URLRequest(url: try XCTUnwrap(URL(string: endpoint)))
        request.httpMethod = "POST"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["localId": uid, "emailVerified": true])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    @MainActor func testPetInvitationCanBeAcceptedByVerifiedRecipient() async throws {
        guard FirebaseApp.app()?.options.projectID == "demo-pawly", PawlyApp.usesLocalEmulators else {
            throw XCTSkip("Local Firebase emulators required")
        }
        let suffix = UUID().uuidString.prefix(8).lowercased()
        let username = "guest" + suffix
        let visitor = username + "@example.test"
        let password = UUID().uuidString
        let session = PawlySession()
        defer { try? session.signOut() }
        try await session.register(email: visitor, password: password, displayName: "Guest", username: username)
        let guest = try XCTUnwrap(Auth.auth().currentUser?.uid)
        try session.signOut()
        try await verifyInEmulator(guest)
        let owner = "owner" + suffix
        let address = owner + "@example.test"
        try await session.register(email: address, password: password, displayName: "Owner", username: owner)
        let sender = try XCTUnwrap(Auth.auth().currentUser?.uid)
        try session.signOut()
        try await verifyInEmulator(sender)
        try await session.signIn(email: address, password: password)
        let pet = PawlyPet(id: suffix, name: "Uma", breed: "", age: "", description: "", photoURL: "", species: "Perro")
        let repository = FirestorePetRepository()
        XCTAssertEqual(Auth.auth().currentUser?.uid, sender)
        try await repository.insert(pet)
        async let care: Void = repository.ensureSharedPet(pet)
        async let diary: Void = repository.ensureSharedPet(pet)
        _ = try await (care, diary)
        XCTAssertEqual(Auth.auth().currentUser?.uid, sender)
        try await PawlyPetStore().invite("@" + username, role: "reader", pet: pet)
        try session.signOut()
        try await session.signIn(email: visitor, password: password)
        XCTAssertEqual(Auth.auth().currentUser?.uid, guest)
        let receiver = FirestorePetRepository()
        let pending = try await receiver.pendingInvitations()
        let invite = try XCTUnwrap(pending.first)
        XCTAssertEqual(invite.ownerUID, sender)
        try await receiver.respondToInvitation(invite, accept: true)
        let remaining = try await receiver.pendingInvitations()
        XCTAssertTrue(remaining.isEmpty)
        let member = try await Firestore.firestore().collection("sharedPets").document(invite.sharedPetID)
            .collection("members").document(guest).getDocument(source: .server)
        XCTAssertEqual(member.get("role") as? String, "reader")
    }

    @MainActor func testEventInterestAndCounterCommitTogether() async throws {
        let uid = try await register()
        defer { try? Auth.auth().signOut() }
        try await verifyInEmulator(uid)
        try await Self.refreshVerifiedSession()
        let events = PawlyEventsStore()
        let item = PawlyEventItem(id: UUID().uuidString, title: "Paseo", description: "Paseo por el parque",
                                  category: "Ruta", location: "Parque", dateText: "Mañana",
                                  startAt: Date().addingTimeInterval(86400), timeZoneID: "Europe/Madrid",
                                  organizerName: "Fixture", organizerUID: uid, interestedCount: 0,
                                  interestedByMe: false)
        let ref = Firestore.firestore().collection("events").document(item.id)
        try await ref.setData([
            "title": item.title, "description": item.description, "category": item.category,
            "location": item.location, "dateText": item.dateText, "startAt": item.startAt,
            "timeZoneId": item.timeZoneID, "organizerName": item.organizerName, "organizerUid": uid,
            "interestedCount": 0, "createdAt": FieldValue.serverTimestamp()
        ])
        for expected in [1, 0] {
            try await events.toggleInterest(item)
            let interested = try await events.interested(in: item)
            let saved = try await ref.getDocument(source: .server)
            XCTAssertEqual(interested, expected == 1)
            XCTAssertEqual(saved.get("interestedCount") as? Int, expected)
        }
    }
}
