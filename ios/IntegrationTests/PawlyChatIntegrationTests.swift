import XCTest
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
@testable import Pawly

final class PawlyChatIntegrationTests: XCTestCase {
    // The emulator accepts a local fixture credential for setup. The store always uses the signed-in SDK.
    @MainActor private func seed(_ documents: [(String, [String: Any])], delete: Bool = false) async throws {
        let base = "projects/demo-pawly/databases/(default)/documents"
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8080/v1/" + base + ":commit"))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let writes = documents.map { path, fields -> [String: Any] in
            let name = base + "/" + path
            if delete { return ["delete": name] }
            return ["update": ["name": name, "fields": fields]]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["writes": writes])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    @MainActor func testFeedContinuationUsesLastRawDocumentWhenAuthorIsBlocked() async throws {
        guard FirebaseApp.app()?.options.projectID == "demo-pawly", PawlyApp.usesLocalEmulators else {
            throw XCTSkip("Requires the local emulator")
        }
        let uid = try await Auth.auth().signInAnonymously().user.uid
        defer { try? Auth.auth().signOut() }
        var documents = [(String, [String: Any])]()
        for index in 100 ... 191 {
            documents.append(("posts/p" + String(index), [
                "authorId": ["stringValue": index == 142 ? "blocked" : uid],
                "createdAt": ["timestampValue": "2090-01-01T00:00:00Z"]
            ]))
        }
        documents.append(("users/" + uid + "/blocked/blocked", ["uid": ["stringValue": "blocked"]]))
        try await seed(documents)
        let store = PawlyCommunityStore()
        store.listenFeed()
        defer { store.stopFeed() }
        for _ in 0 ..< 100 {
            if store.feedPrivacyReady && store.feedCursor != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let start = try XCTUnwrap(store.feedCursor)
        XCTAssertEqual(start.documentID, "p142")
        XCTAssertEqual(store.posts.count, 49)
        XCTAssertFalse(store.posts.contains { $0.authorId == "blocked" })
        let second = try await store.feedPage(filter: PawlyFeedFilter(), author: nil, after: start)
        let next = try XCTUnwrap(second.next)
        XCTAssertEqual(second.posts.count, 40)
        let last = try await store.feedPage(filter: PawlyFeedFilter(), author: nil, after: next)
        XCTAssertNil(last.next)
        let ids = (store.posts + second.posts + last.posts).map(\.id).filter { $0.hasPrefix("p") }
        store.stopFeed()
        try await seed(documents, delete: true)
        XCTAssertEqual(ids, (100 ... 191).reversed().filter { $0 != 142 }.map { "p" + String($0) })
    }

    @MainActor func testOlderChatMessagesAndLiveReplacementAtWindowLimit() async throws {
        guard FirebaseApp.app()?.options.projectID == "demo-pawly", PawlyApp.usesLocalEmulators else {
            throw XCTSkip("Run with local Auth and Firestore emulators")
        }
        let uid = try await Auth.auth().signInAnonymously().user.uid
        defer { try? Auth.auth().signOut() }
        let id = UUID().uuidString
        let path = "conversations/" + id
        func message(_ n: Int) -> (String, [String: Any]) {
            (path + "/messages/m" + String(n), [
                "createdAt": ["timestampValue": "2026-01-01T00:00:0" + String(n) + "Z"],
                "senderId": ["stringValue": uid], "text": ["stringValue": String(n)]
            ])
        }
        try await seed([(path, ["participants": ["arrayValue": ["values": [
            ["stringValue": uid], ["stringValue": "other-fixture"]
        ]]]])] + (1 ... 3).map(message))
        let store = PawlyCommunityStore()
        defer { store.stopMessages() }
        let first = expectation(description: "Only the two latest messages are shown")
        let replaced = expectation(description: "A fourth message replaces the oldest visible one")
        store.listenMessages(conversationID: id, limit: 2) { result in
            switch result {
            case .success(let (page, more)) where more:
                switch page.map(\.id) {
                case ["m2", "m3"]: first.fulfill()
                case ["m3", "m4"]: replaced.fulfill()
                default: break
                }
            case .failure(let error): XCTFail(error.localizedDescription)
            default: break
            }
        }
        await fulfillment(of: [first], timeout: 15)
        try await seed([message(4)])
        await fulfillment(of: [replaced], timeout: 15)
        let expanded = expectation(description: "The whole history is returned in display order")
        store.listenMessages(conversationID: id, limit: 4) { result in
            switch result {
            case .success(let (page, more)) where page.map(\.id) == ["m1", "m2", "m3", "m4"]:
                XCTAssertFalse(more)
                expanded.fulfill()
            case .failure(let error): XCTFail(error.localizedDescription)
            default: break
            }
        }
        await fulfillment(of: [expanded], timeout: 15)
    }
}
