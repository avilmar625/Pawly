import XCTest
@testable import Pawly

private enum TestFailure: Error { case denied }

@MainActor private final class FakePets: PawlyPetRepository {
    var uid: String? = "fake-" + UUID().uuidString
    var care: any PawlyCareRepository { fatalError("Unexpected domain request") }
    var routines: any PawlyRoutineRepository { fatalError("Unexpected domain request") }
    var passport: any PawlyPassportRepository { fatalError("Unexpected domain request") }
    var diary: any PawlyDiaryRepository { fatalError("Unexpected domain request") }
    var gallery: any PawlyGalleryRepository { fatalError("Unexpected domain request") }
    var invitations: any PawlyInvitationRepository { fatalError("Unexpected domain request") }
    var profiles: [PawlyPet] = []
    var choice = PawlyPetSelection(id: nil, name: nil)
    var saved = [String]()
    var fail = false
    var receive: ((PawlyPetEvent) -> Void)?
    var removed = false
    func loadProfiles(uid: String) async throws -> [PawlyPet] {
        if fail { throw TestFailure.denied }
        return profiles
    }
    func loadSelection(uid: String) async -> PawlyPetSelection { choice }
    func saveSelection(
        _ pet: PawlyPet,
        names: [String],
        uid: String,
        onError: @escaping @MainActor @Sendable (Error) -> Void
    ) {
        saved.append(pet.id)
    }
    func insert(_ pet: PawlyPet) async throws {
        if fail { throw TestFailure.denied }
        profiles.append(pet)
    }
    func update(_ pet: PawlyPet) async throws { throw TestFailure.denied }
    func delete(_ pet: PawlyPet) async throws { profiles.removeAll { $0.id == pet.id } }
    func observe(uid: String, receive: @escaping (PawlyPetEvent) -> Void) -> PawlyObservation {
        self.receive = receive
        return PawlyObservation { [weak self] in self?.removed = true }
    }
    func observeProfile(key: String, receive: @escaping (String?, String?) -> Void) -> PawlyObservation {
        PawlyObservation {}
    }
}

@MainActor private final class FakeCommunity: PawlyCommunityRepository {
    var uid: String? = "viewer"
    var isVerified = true
    var social: any PawlySocialRepository { fatalError("Unexpected social request") }
    var feeds = [(PawlyCommunityEvent) -> Void]()
    var removals = 0
    var acknowledgements = [[String]]()
    var post: PawlyFeedPost?
    func loadPost(_ id: String, uid: String) async throws -> PawlyFeedPost? { post }
    func observe(_ channel: PawlyChannel, uid: String,
                 receive: @escaping (PawlyCommunityEvent) -> Void) -> PawlyObservation
    {
        feeds.append(receive)
        return PawlyObservation { [weak self] in self?.removals += 1 }
    }
    func unread(_ chat: PawlyChat, uid: String) async throws -> Int { 2 }
    func markRead(conversationID: String, ids: [String], uid: String) async throws { acknowledgements.append(ids) }
}

@MainActor final class PawlyRepositoryTests: XCTestCase {
    private func pet(_ id: String) -> PawlyPet {
        PawlyPet(id: id, name: id, breed: "", age: "", description: "", photoURL: "", species: "Perro")
    }
    private func post(_ author: String) -> PawlyFeedPost {
        PawlyFeedPost(id: author, authorId: author, authorName: author, authorPhoto: "", petName: "",
                      text: "Hola", imageURL: "", videoURL: "", category: "STORY", likeCount: 0,
                      commentCount: 0, likedByMe: false, createdAt: nil)
    }

    func testRemoteSelectionTakesPrecedenceAndFailedRefreshPreservesLastGoodState() async {
        let data = FakePets()
        let store = PawlyPetStore(repository: data, defaults: nil)
        data.profiles = [pet("A"), pet("B")]
        data.choice = PawlyPetSelection(id: "B", name: "A")
        await store.loadPets()
        XCTAssertEqual(store.selectedPetID, "B")
        XCTAssertTrue(data.saved.isEmpty)
        data.fail = true
        await store.loadPets()
        XCTAssertFalse(store.isLoading)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertEqual(store.pets, data.profiles)
        data.fail = false
        data.choice = PawlyPetSelection(id: "missing", name: "A")
        await store.loadPets()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.selectedPetID, "A")
    }

    func testFailedSaveDoesNotSelectOrInsertAndDeletingLastPetClearsSelection() async throws {
        let data = FakePets()
        let store = PawlyPetStore(repository: data, defaults: nil)
        data.fail = true
        do {
            try await store.savePet(name: "Sol", breed: "", age: "", species: "Perro", description: "")
            XCTFail("Expected write to fail")
        } catch TestFailure.denied {}
        XCTAssertTrue(store.pets.isEmpty)
        XCTAssertTrue(data.saved.isEmpty)
        data.fail = false
        try await store.savePet(name: " Sol ", breed: "", age: "", species: "Perro", description: "")
        let saved = try XCTUnwrap(store.selectedPet)
        XCTAssertEqual(saved.name, "Sol")
        XCTAssertEqual(data.saved, [saved.id])
        try await store.deletePet(saved)
        XCTAssertTrue(store.pets.isEmpty)
        XCTAssertNil(store.selectedPetID)
    }

    func testStoppedPetObservationIgnoresDelayedProfiles() async {
        let data = FakePets()
        let store = PawlyPetStore(repository: data, defaults: nil)
        store.startListening()
        data.receive?(.owned([pet("A")]))
        store.stopListening()
        data.receive?(.owned([pet("B")]))
        XCTAssertTrue(data.removed)
        XCTAssertEqual(store.pets.map(\.id), ["A"])
    }

    func testFeedWaitsForBothPrivacyListsAndFailsClosed() async throws {
        let data = FakeCommunity()
        let store = PawlyCommunityStore(repository: data)
        store.listenFeed()
        let send = try XCTUnwrap(data.feeds.first)
        send(.feed([post("A"), post("B"), post("C")], nil))
        send(.blocked(["A"], reverse: false))
        XCTAssertTrue(store.posts.isEmpty)
        send(.blocked(["B"], reverse: true))
        XCTAssertEqual(store.posts.map(\.id), ["C"])
        data.post = post("B")
        let blocked = try await store.loadPost("B")
        XCTAssertNil(blocked)
        send(.failure(TestFailure.denied))
        XCTAssertFalse(store.feedPrivacyReady)
        XCTAssertTrue(store.posts.isEmpty)
        XCTAssertNotNil(store.feedError)
    }

    func testOldSubscriptionCannotPublishIntoNewSession() async throws {
        let data = FakeCommunity()
        let store = PawlyCommunityStore(repository: data)
        store.listenFeed()
        let first = try XCTUnwrap(data.feeds.first)
        store.listenFeed()
        XCTAssertEqual(data.removals, 1)
        let current = try XCTUnwrap(data.feeds.last)
        current(.blocked([], reverse: false))
        current(.blocked([], reverse: true))
        current(.feed([post("current")], nil))
        first(.feed([post("obsolete")], nil))
        XCTAssertEqual(store.posts.map(\.id), ["current"])
        store.stopFeed()
        XCTAssertTrue(store.posts.isEmpty)
        XCTAssertEqual(data.removals, 2)
    }

    func testReadAcknowledgementsIgnoreMyMessagesDuplicatesAndExistingReceipts() async {
        let data = FakeCommunity()
        let store = PawlyCommunityStore(repository: data)
        func message(_ id: String, _ author: String, _ readers: [String] = []) -> PawlyChatMessage {
            PawlyChatMessage(
                id: id,
                senderID: author,
                text: "",
                imageURL: "",
                videoURL: "",
                readBy: readers,
                createdAt: nil
            )
        }
        let items = [message("a", "viewer"), message("b", "other", ["viewer"]),
                     message("c", "other"), message("c", "other")]
        data.isVerified = false
        await store.markRead(conversationID: "test", messages: items)
        XCTAssertTrue(data.acknowledgements.isEmpty)
        data.isVerified = true
        await store.markRead(conversationID: "test", messages: items)
        XCTAssertEqual(data.acknowledgements, [["c"]])
    }
}
