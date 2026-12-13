import Foundation
import CoreLocation
import FirebaseAuth
import FirebaseFirestore

enum PawlyChannel {
    case feed, chats, notifications
    case messages(String, Int)
}

enum PawlyCommunityEvent {
    case feed([PawlyFeedPost], DocumentSnapshot?)
    case blocked(Set<String>, reverse: Bool)
    case notifications(Int)
    case chats([PawlyChat])
    case messages([PawlyChatMessage], Bool)
    case failure(Error)
}

@MainActor protocol PawlyCommunityRepository: AnyObject {
    var uid: String? { get }
    var isVerified: Bool { get }
    var social: any PawlySocialRepository { get }
    func loadPost(_ id: String, uid: String) async throws -> PawlyFeedPost?
    func observe(_ channel: PawlyChannel, uid: String, receive: @escaping (PawlyCommunityEvent) -> Void)
        -> PawlyObservation
    func unread(_ chat: PawlyChat, uid: String) async throws -> Int
    func markRead(conversationID: String, ids: [String], uid: String) async throws
}

@MainActor protocol PawlySocialRepository {
    func feedPage(filter: PawlyFeedFilter, author: String?, after cursor: DocumentSnapshot?) async throws
        -> (posts: [PawlyFeedPost], next: DocumentSnapshot?)
    func publish(
        text: String,
        petName: String,
        category: String,
        imageURL: String,
        videoURL: String,
        lostArea: CLLocationCoordinate2D?,
        mention: String?
    ) async throws -> String
    func editLostPost(_ original: PawlyFeedPost, text: String, pin: PawlyLostPinEdit,
                      media: (image: String, video: String)?) async throws -> PawlyFeedPost
    func loadLostPetSubscription() async throws -> PawlyLostPetSubscription?
    func disableLostPetSubscription() async throws
    func saveLostPetSubscription(
        enabled: Bool,
        radiusKm: Int,
        latitude: Double,
        longitude: Double
    ) async throws
    func publishLostPetAlert(postID: String, dogName: String, coordinate: CLLocationCoordinate2D) async throws -> Int
    func toggleLike(_ post: PawlyFeedPost) async throws
    func listenComments(postID: String, threadID: String?, limit: Int,
                        onUpdate: @escaping (Result<([PawlyFeedComment], Bool), Error>) -> Void)
        -> ListenerRegistration
    func comment(postID: String, id: String) async throws -> PawlyFeedComment?
    func addComment(postID: String, text: String, replyingTo target: PawlyFeedComment?) async throws
    func publicUser(_ id: String) async throws -> PawlyPublicUser?
    func searchUsers(_ query: String) async throws -> [PawlyPublicUser]
    func setFollowing(_ user: PawlyPublicUser, follow shouldFollow: Bool) async throws
    func blockUser(_ user: PawlyPublicUser) async throws
    func unblockUser(_ userID: String) async throws
    func loadBlockedUsers() async throws -> [PawlyBlockedUser]
    func reportUser(_ user: PawlyPublicUser, reason: String) async throws
    func startConversation(username: String) async throws -> String
    func startConversation(userID other: String) async throws -> String
    func sendMessage(
        conversationID: String,
        text: String,
        imageURL: String,
        videoURL: String,
        sharedProfileUID: String?,
        messageID: String?,
        file: (kind: String, data: Data)?
    ) async throws
    func privateFile(chat: String, message: PawlyChatMessage) async throws -> Data
}

@MainActor final class FirestoreCommunityRepository: PawlyCommunityRepository {
    let db = Firestore.firestore()
    let auth = Auth.auth()
    var social: any PawlySocialRepository { self }
    var uid: String? { auth.currentUser?.uid }
    var isVerified: Bool { auth.currentUser?.isEmailVerified == true }
    func requireVerified() throws {
        guard uid != nil else { throw PawlyCommunityError.notSignedIn }
        guard isVerified else { throw PawlyCommunityError.verifyEmail }
    }
    static func feedPost(_ d: DocumentSnapshot, uid: String) -> PawlyFeedPost {
        let x = d.data() ?? [:], likes = x["likedBy"] as? [String] ?? []
        return PawlyFeedPost(id: d.documentID, authorId: x["authorId"] as? String ?? "",
                             authorName: x["authorName"] as? String ?? "Usuario Pawly",
                             authorPhoto: x["authorPhoto"] as? String ?? "",
                             petName: x["dogName"] as? String ?? "", text: x["text"] as? String ?? "",
                             imageURL: x["imageUrl"] as? String ?? "", videoURL: x["videoUrl"] as? String ?? "",
                             category: x["category"] as? String ?? "STORY", likeCount: x["likeCount"] as? Int ?? 0,
                             commentCount: x["commentCount"] as? Int ?? 0, likedByMe: likes.contains(uid),
                             createdAt: (x["createdAt"] as? Timestamp)?.dateValue(),
                             mentionID: x["mentionUid"] as? String, areaChanged: x["lostAreaEdited"] as? Bool ?? false,
                             lostLatCell: x["lostLatCell"] as? Int, lostLonCell: x["lostLonCell"] as? Int)
    }

    func loadPost(_ id: String, uid: String) async throws -> PawlyFeedPost? {
        let document = try await db.collection("posts").document(id).getDocument()
        guard document.exists, let data = document.data() else { return nil }
        let authorID = data["authorId"] as? String ?? ""
        guard !authorID.isEmpty else { return nil }
        async let blockedByMe = Firestore.firestore().collection("users").document(uid).collection("blocked")
            .document(authorID)
            .getDocument()
        async let blockedAuthor = Firestore.firestore().collection("users").document(authorID).collection("blocked")
            .document(uid)
            .getDocument()
        let (blocked, blockedBack) = try await (blockedByMe, blockedAuthor)
        guard !blocked.exists && !blockedBack.exists else { return nil }
        return Self.feedPost(document, uid: uid)
    }

    func observe(_ channel: PawlyChannel, uid: String,
                 receive: @escaping (PawlyCommunityEvent) -> Void) -> PawlyObservation
    {
        var listeners: [ListenerRegistration] = []
        func privacy(_ reverse: Bool, requireServer: Bool) {
            let path = reverse ? "blockedBy" : "blocked"
            let registration = db.collection("users").document(uid).collection(path)
                .addSnapshotListener(includeMetadataChanges: requireServer) { snapshot, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    guard let snapshot, !requireServer || !snapshot.metadata.isFromCache else { return }
                    receive(.blocked(Set(snapshot.documents.map(\.documentID)), reverse: reverse))
                }
            listeners.append(registration)
        }

        switch channel {
        case .feed:
            listeners.append(db.collection("posts").order(by: "createdAt", descending: true)
                .limit(to: 51).addSnapshotListener(includeMetadataChanges: true) { snap, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    guard let snap else { return }
                    let page = snap.documents.prefix(50)
                    receive(.feed(
                        page.map { Self.feedPost($0, uid: uid) },
                        snap.documents.count > 50 ? page.last : nil
                    ))
                })
            privacy(false, requireServer: true)
            privacy(true, requireServer: true)
        case .chats:
            listeners.append(db.collection("conversations").whereField("participants", arrayContains: uid)
                .addSnapshotListener { snap, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    let chats = (snap?.documents.compactMap { d -> PawlyChat? in
                        let x = d.data()
                        let participants = x["participants"] as? [String] ?? []
                        guard let other = participants.first(where: { $0 != uid }) else { return nil }
                        let names = x["participantNames"] as? [String: String] ?? [:]
                        return PawlyChat(
                            id: d.documentID,
                            otherUserID: other,
                            otherUserName: names[other] ?? "Usuario Pawly",
                            lastMessage: x["lastMessage"] as? String ?? "",
                            updatedAt: (x["updatedAt"] as? Timestamp)?.dateValue()
                        )
                    } ?? []).sorted {
                        ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast)
                    }
                    receive(.chats(chats))
                })
            privacy(false, requireServer: false)
            privacy(true, requireServer: false)
        case .notifications:
            listeners.append(db.collection("users").document(uid).collection("notifications")
                .whereField("read", isEqualTo: false).limit(to: 60).addSnapshotListener { snap, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    receive(.notifications(snap?.documents.count ?? 0))
                })
        case let .messages(conversationID, limit):
            listeners.append(db.collection("conversations").document(conversationID).collection("messages")
                .order(by: "createdAt", descending: true).limit(to: limit + 1)
                .addSnapshotListener { snapshot, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    guard let snapshot else { return }
                    let documents = snapshot.documents
                    let messages = documents.prefix(limit).reversed().map { document in
                        let fields = document.data()
                        return PawlyChatMessage(
                            fileKind: fields["fileKind"] as? String ?? "",
                            partCount: fields["partCount"] as? Int ?? 0,
                            sharedProfileUID: fields["sharedProfileUid"] as? String,
                            id: document.documentID,
                            senderID: fields["senderId"] as? String ?? "",
                            text: fields["text"] as? String ?? "",
                            imageURL: fields["imageUrl"] as? String ?? "",
                            videoURL: fields["videoUrl"] as? String ?? "",
                            readBy: fields["readBy"] as? [String] ?? [],
                            createdAt: (fields["createdAt"] as? Timestamp)?.dateValue()
                        )
                    }
                    receive(.messages(messages, documents.count > limit))
                })
        }
        return PawlyObservation { listeners.forEach { $0.remove() } }
    }

    func unread(_ chat: PawlyChat, uid: String) async throws -> Int {
        let docs = try await db.collection("conversations").document(chat.id)
            .collection("messages")
            .whereField("senderId", isEqualTo: chat.otherUserID)
            .order(by: "createdAt", descending: true)
            .limit(to: 100)
            .getDocuments()
        return docs.documents.filter { document in
            let readBy = document.get("readBy") as? [String] ?? []
            return !readBy.contains(uid)
        }.count
    }

    func markRead(conversationID: String, ids: [String], uid: String) async throws {
        guard self.uid == uid, isVerified else { throw PawlyCommunityError.notSignedIn }
        let collection = db.collection("conversations").document(conversationID).collection("messages")
        let pending = ids.map { collection.document($0) }
        for offset in stride(from: 0, to: pending.count, by: 400) {
            let group = pending[offset ..< min(offset + 400, pending.count)]
            _ = try await db.pawlyTransaction(Void.self) { transaction, failure -> Any? in
                do {
                    // Another device may have acknowledged a message since this snapshot.
                    let snapshots = try group.map { try transaction.getDocument($0) }
                    for document in snapshots
                        where document.exists && !((document.get("readBy") as? [String] ?? []).contains(uid))
                    {
                        transaction.updateData(
                            ["readBy": FieldValue.arrayUnion([uid])],
                            forDocument: document.reference
                        )
                    }
                } catch {
                    failure?.pointee = error as NSError
                }
                return nil
            }
        }
    }
}
