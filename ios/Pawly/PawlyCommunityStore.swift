import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class PawlyCommunityStore: ObservableObject {
    @Published var posts: [PawlyFeedPost] = []
    @Published var chats: [PawlyChat] = []
    @Published var unreadMessageCounts: [String: Int] = [:]
    @Published var unreadMessageCount = 0
    @Published var unreadNotificationCount = 0
    @Published var statusMessage: String?
    let db = Firestore.firestore()
    let auth = Auth.auth()
    private var feedListener: ListenerRegistration?
    private var blockedFeedListener: ListenerRegistration?
    private var blockedByFeedListener: ListenerRegistration?
    private var chatsListener: ListenerRegistration?
    private var blockedChatsListener: ListenerRegistration?
    private var blockedByChatsListener: ListenerRegistration?
    private var notificationListener: ListenerRegistration?
    private var messageSubscription: UUID?
    private var messageListener: ListenerRegistration?
    private var pendingReadReceipts = Set<DocumentReference>()
    @Published private(set) var feedLoading = false
    @Published private(set) var feedError: String?
    @Published private(set) var feedCursor: DocumentSnapshot?
    @Published private(set) var chatsLoading = false
    private var feedSession = UUID()
    private var cachedFeed: [PawlyFeedPost] = []
    private var blockedFeedIDs: Set<String> = []
    private var blockedByFeedIDs: Set<String> = []
    private var cachedChats: [PawlyChat] = []
    private var blockedChatIDs: Set<String> = []
    private var blockedByChatIDs: Set<String> = []
    var uid: String? { auth.currentUser?.uid }
    var isVerified: Bool { auth.currentUser?.isEmailVerified == true }
    func requireVerified() throws {
        guard uid != nil else { throw PawlyCommunityError.notSignedIn }
        guard isVerified else { throw PawlyCommunityError.verifyEmail }
    }
    private func refreshVisibleFeed() {
        let hiddenIDs = blockedFeedIDs.union(blockedByFeedIDs)
        feedPrivacyReady = receivedBlocked && receivedBlockedBy
        posts = feedPrivacyReady ? cachedFeed.filter { !hiddenIDs.contains($0.authorId) } : []
    }

    func loadPost(_ id: String) async throws -> PawlyFeedPost? {
        guard !id.isEmpty, id.count <= 128, let currentUID = uid else { return nil }
        let document = try await db.collection("posts").document(id).getDocument()
        guard document.exists, let data = document.data() else { return nil }
        let authorID = data["authorId"] as? String ?? ""
        guard !authorID.isEmpty else { return nil }
        async let blockedByMe = db.collection("users").document(currentUID).collection("blocked").document(authorID)
            .getDocument()
        async let blockedAuthor = db.collection("users").document(authorID).collection("blocked").document(currentUID)
            .getDocument()
        let (blocked, blockedBack) = try await(blockedByMe, blockedAuthor)
        guard !blocked.exists && !blockedBack.exists,
              !blockedFeedIDs.contains(authorID),
              !blockedByFeedIDs.contains(authorID) else { return nil }
        let likes = data["likedBy"] as? [String] ?? []
        return PawlyFeedPost(
            id: document.documentID,
            authorId: authorID,
            authorName: data["authorName"] as? String ?? "Usuario Pawly",
            authorPhoto: data["authorPhoto"] as? String ?? "",
            petName: data["dogName"] as? String ?? "",
            text: data["text"] as? String ?? "",
            imageURL: data["imageUrl"] as? String ?? "",
            videoURL: data["videoUrl"] as? String ?? "",
            category: data["category"] as? String ?? "STORY",
            likeCount: data["likeCount"] as? Int ?? 0,
            commentCount: data["commentCount"] as? Int ?? 0,
            likedByMe: likes.contains(currentUID),
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue(), mentionID: data["mentionUid"] as? String,
            areaChanged: data["lostAreaEdited"] as? Bool ?? false,
            lostLatCell: data["lostLatCell"] as? Int, lostLonCell: data["lostLonCell"] as? Int
        )
    }

    var hiddenFeedAuthors: Set<String> { blockedFeedIDs.union(blockedByFeedIDs) }
    @Published private(set) var feedPrivacyReady = false
    private var receivedBlocked = false
    private var receivedBlockedBy = false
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
    func listenFeed() {
        guard let uid else { return }
        stopFeed()
        let session = feedSession
        feedLoading = true
        feedError = nil
        feedListener = db.collection("posts").order(by: "createdAt", descending: true)
            .limit(to: 51).addSnapshotListener(includeMetadataChanges: true) { [weak self] snap, error in
                guard let self, self.uid == uid, self.feedSession == session else { return }
                self.feedLoading = false
                if let error { self.feedError = PawlyServiceMessage.key(for: error)
                    return
                }
                guard let snap else { return }
                let page = snap.documents.prefix(50)
                self.feedCursor = snap.documents.count > 50 ? page.last : nil
                self.cachedFeed = page.map { Self.feedPost($0, uid: uid) }
                self.refreshVisibleFeed()
            }
        blockedFeedListener = db.collection("users").document(uid).collection("blocked")
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snap, error in
                guard let self, self.uid == uid, self.feedSession == session else { return }
                if let error { self.receivedBlocked = false
                    self.refreshVisibleFeed()
                    self.feedError = PawlyServiceMessage.key(for: error)
                    return
                }
                guard let snap, !snap.metadata.isFromCache else { return }
                self.receivedBlocked = true
                self.blockedFeedIDs = Set(snap.documents.map { $0.documentID })
                self.refreshVisibleFeed()
            }
        blockedByFeedListener = db.collection("users").document(uid).collection("blockedBy")
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snap, error in
                guard let self, self.uid == uid, self.feedSession == session else { return }
                if let error { self.receivedBlockedBy = false
                    self.refreshVisibleFeed()
                    self.feedError = PawlyServiceMessage.key(for: error)
                    return
                }
                guard let snap, !snap.metadata.isFromCache else { return }
                self.receivedBlockedBy = true
                self.blockedByFeedIDs = Set(snap.documents.map { $0.documentID })
                self.refreshVisibleFeed()
            }
    }

    func stopFeed() {
        feedSession = UUID()
        cachedFeed = []
        feedCursor = nil
        feedLoading = false
        feedPrivacyReady = false
        receivedBlocked = false
        receivedBlockedBy = false
        posts = []
        feedListener?.remove()
        blockedFeedListener?.remove()
        blockedByFeedListener?.remove()
        feedListener = nil
        blockedFeedListener = nil
        blockedByFeedListener = nil
    }
    private func refreshVisibleChats() {
        let hiddenIDs = blockedChatIDs.union(blockedByChatIDs)
        let visibleChats = cachedChats.filter { !hiddenIDs.contains($0.otherUserID) }
        let visibleIDs = Set(visibleChats.map(\.id))
        unreadMessageCounts = unreadMessageCounts.filter { visibleIDs.contains($0.key) }
        unreadMessageCount = unreadMessageCounts.values.reduce(0, +)
        chats = visibleChats.map { chat in
            var updated = chat
            updated.unreadCount = unreadMessageCounts[chat.id] ?? 0
            return updated
        }
    }

    func refreshUnreadMessageCounts() async {
        guard let uid else {
            unreadMessageCounts = [:]
            unreadMessageCount = 0
            refreshVisibleChats()
            return
        }
        let hiddenIDs = blockedChatIDs.union(blockedByChatIDs)
        var updatedCounts: [String: Int] = [:]
        for chat in cachedChats where !hiddenIDs.contains(chat.otherUserID) {
            do {
                let docs = try await db.collection("conversations").document(chat.id)
                    .collection("messages")
                    .whereField("senderId", isEqualTo: chat.otherUserID)
                    .order(by: "createdAt", descending: true)
                    .limit(to: 100)
                    .getDocuments()
                updatedCounts[chat.id] = docs.documents.filter { document in
                    let readBy = document.get("readBy") as? [String] ?? []
                    return !readBy.contains(uid)
                }.count
            } catch {
                updatedCounts[chat.id] = unreadMessageCounts[chat.id] ?? 0
                statusMessage = error.localizedDescription
            }
        }
        unreadMessageCounts = updatedCounts
        unreadMessageCount = updatedCounts.values.reduce(0, +)
        refreshVisibleChats()
    }

    func listenNotifications() {
        guard let uid else { return }
        notificationListener?.remove()
        notificationListener = db.collection("users").document(uid)
            .collection("notifications")
            .whereField("read", isEqualTo: false)
            .limit(to: 60)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    self.statusMessage = PawlyServiceMessage.key(for: error)
                    return
                }
                self.unreadNotificationCount = snapshot?.documents.count ?? 0
            }
    }

    func stopNotifications() {
        notificationListener?.remove()
        notificationListener = nil
    }

    func listenChats() {
        guard let uid else { return }
        chatsListener?.remove()
        blockedChatsListener?.remove()
        blockedByChatsListener?.remove()
        chatsLoading = true
        statusMessage = nil
        chatsListener = db.collection("conversations").whereField("participants", arrayContains: uid)
            .addSnapshotListener { [weak self] snap, error in
                guard let self, self.uid == uid else { return }
                self.chatsLoading = false
                if let error { self.statusMessage = PawlyServiceMessage.key(for: error)
                    return
                }
                self.cachedChats = (snap?.documents.compactMap { d -> PawlyChat? in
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
                self.refreshVisibleChats()
                Task {
                    await self.refreshUnreadMessageCounts()
                }
            }
        blockedChatsListener = db.collection("users").document(uid).collection("blocked")
            .addSnapshotListener { [weak self] snap, error in
                guard let self else { return }
                if let error { self.statusMessage = PawlyServiceMessage.key(for: error)
                    return
                }
                self.blockedChatIDs = Set(snap?.documents.map { $0.documentID } ?? [])
                self.refreshVisibleChats()
                Task {
                    await self.refreshUnreadMessageCounts()
                }
            }
        blockedByChatsListener = db.collection("users").document(uid).collection("blockedBy")
            .addSnapshotListener { [weak self] snap, error in
                guard let self else { return }
                if let error { self.statusMessage = PawlyServiceMessage.key(for: error)
                    return
                }
                self.blockedByChatIDs = Set(snap?.documents.map { $0.documentID } ?? [])
                self.refreshVisibleChats()
                Task {
                    await self.refreshUnreadMessageCounts()
                }
            }
    }
    func listenMessages(conversationID: String, limit: Int,
                        onUpdate: @escaping (Result<([PawlyChatMessage], Bool), Error>) -> Void)
    {
        stopMessages()
        guard let uid else { onUpdate(.failure(PawlyCommunityError.notSignedIn))
            return
        }
        let subscription = UUID()
        messageSubscription = subscription
        messageListener = db.collection("conversations").document(conversationID).collection("messages")
            .order(by: "createdAt", descending: true).limit(to: limit + 1)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, self.messageSubscription == subscription else { return }
                guard self.uid == uid else { onUpdate(.failure(PawlyCommunityError.notSignedIn))
                    return
                }
                if let error { onUpdate(.failure(error))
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
                onUpdate(.success((messages, documents.count > limit)))
            }
    }
    func markRead(conversationID: String, messages: [PawlyChatMessage]) async {
        guard let uid, isVerified else { return }
        let collection = db.collection("conversations").document(conversationID).collection("messages")
        let pending = messages.filter { $0.senderID != uid && !$0.readBy.contains(uid) }
            .map { collection.document($0.id) }.filter { !pendingReadReceipts.contains($0) }
        guard !pending.isEmpty else { return }
        pendingReadReceipts.formUnion(pending)
        defer { pendingReadReceipts.subtract(pending) }
        do {
            for offset in stride(from: 0, to: pending.count, by: 400) {
                let group = pending[offset ..< min(offset + 400, pending.count)]
                _ = try await db.runTransaction { transaction, failure -> Any? in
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
            await refreshUnreadMessageCounts()
        } catch {
            statusMessage = PawlyServiceMessage.key(for: error)
        }
    }
    func stopChats() {
        chatsListener?.remove()
        blockedChatsListener?.remove()
        blockedByChatsListener?.remove()
        chatsListener = nil
        blockedChatsListener = nil
        blockedByChatsListener = nil
        stopNotifications()
    }
    func stopMessages() {
        messageSubscription = nil
        messageListener?.remove()
        messageListener = nil
    }
}
