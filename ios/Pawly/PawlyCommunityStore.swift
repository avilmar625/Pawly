import Foundation
import CoreLocation
import Combine
import FirebaseFirestore

@MainActor
final class PawlyCommunityStore: ObservableObject {
    @Published var posts: [PawlyFeedPost] = []
    @Published var chats: [PawlyChat] = []
    @Published var unreadMessageCounts: [String: Int] = [:]
    @Published var unreadMessageCount = 0
    @Published var unreadNotificationCount = 0
    @Published var statusMessage: String?
    private let repository: any PawlyCommunityRepository
    private var feedListener: PawlyObservation?
    private var chatsListener: PawlyObservation?
    private var notificationListener: PawlyObservation?
    private var messageListener: PawlyObservation?
    private var messageSubscription = UUID()
    private var chatSession = UUID()
    private var notificationSession = UUID()
    private var unreadRequest = UUID()
    private var pendingReadReceipts = Set<String>()
    private var chatBlocksReady = Set<Bool>()

    convenience init() { self.init(repository: FirestoreCommunityRepository()) }
    init(repository: any PawlyCommunityRepository) { self.repository = repository }
    var uid: String? { repository.uid }
    var isVerified: Bool { repository.isVerified }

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
    private func refreshVisibleFeed() {
        let hiddenIDs = blockedFeedIDs.union(blockedByFeedIDs)
        feedPrivacyReady = receivedBlocked && receivedBlockedBy
        posts = feedPrivacyReady ? cachedFeed.filter { !hiddenIDs.contains($0.authorId) } : []
    }

    func loadPost(_ id: String) async throws -> PawlyFeedPost? {
        guard !id.isEmpty, id.count <= 128, let currentUID = uid else { return nil }
        guard let post = try await repository.loadPost(id, uid: currentUID),
              uid == currentUID, !hiddenFeedAuthors.contains(post.authorId) else { return nil }
        return post
    }

    func feedPage(filter: PawlyFeedFilter, author: String?, after cursor: DocumentSnapshot?) async throws
        -> (posts: [PawlyFeedPost], next: DocumentSnapshot?)
    {
        let session = feedSession
        guard let uid, feedPrivacyReady else { throw PawlyCommunityError.notSignedIn }
        let page = try await repository.social.feedPage(filter: filter, author: author, after: cursor)
        guard session == feedSession, uid == self.uid, feedPrivacyReady else { throw PawlyCommunityError.notSignedIn }
        return page
    }

    var hiddenFeedAuthors: Set<String> { blockedFeedIDs.union(blockedByFeedIDs) }
    @Published private(set) var feedPrivacyReady = false
    private var receivedBlocked = false
    private var receivedBlockedBy = false
    func listenFeed() {
        stopFeed()
        guard let uid else { return }
        let session = feedSession
        feedLoading = true
        feedError = nil
        feedListener = repository.observe(.feed, uid: uid) { [weak self] change in
            guard let self, self.uid == uid, self.feedSession == session else { return }
            switch change {
            case let .feed(posts, cursor):
                self.feedLoading = false
                self.cachedFeed = posts
                self.feedCursor = cursor
            case let .blocked(ids, reverse):
                if reverse {
                    self.blockedByFeedIDs = ids
                    self.receivedBlockedBy = true
                } else {
                    self.blockedFeedIDs = ids
                    self.receivedBlocked = true
                }
            case let .failure(error):
                self.feedLoading = false
                self.receivedBlocked = false
                self.receivedBlockedBy = false
                self.feedError = PawlyServiceMessage.key(for: error)
            default: return
            }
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
        feedListener = nil
        blockedFeedIDs = []
        blockedByFeedIDs = []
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
        guard chatBlocksReady.count == 2 else { return }
        let request = UUID()
        unreadRequest = request
        let hiddenIDs = blockedChatIDs.union(blockedByChatIDs)
        var updatedCounts: [String: Int] = [:]
        for chat in cachedChats where !hiddenIDs.contains(chat.otherUserID) {
            do {
                updatedCounts[chat.id] = try await repository.unread(chat, uid: uid)
            } catch {
                guard request == unreadRequest, self.uid == uid else { return }
                updatedCounts[chat.id] = unreadMessageCounts[chat.id] ?? 0
                statusMessage = error.localizedDescription
            }
            guard request == unreadRequest, self.uid == uid else { return }
        }
        unreadMessageCounts = updatedCounts
        refreshVisibleChats()
    }

    func listenNotifications() {
        stopNotifications()
        guard let uid else { return }
        let session = notificationSession
        notificationListener = repository.observe(.notifications, uid: uid) { [weak self] event in
            guard let self, self.uid == uid, session == self.notificationSession else { return }
            switch event {
            case let .notifications(count): self.unreadNotificationCount = count
            case let .failure(error): self.statusMessage = PawlyServiceMessage.key(for: error)
            default: break
            }
        }
    }

    func stopNotifications() {
        notificationSession = UUID()
        notificationListener?.remove()
        notificationListener = nil
    }

    func listenChats() {
        resetChats()
        guard let uid else { return }
        let session = chatSession
        chatsLoading = true
        statusMessage = nil
        chatsListener = repository.observe(.chats, uid: uid) { [weak self] change in
            guard let self, self.uid == uid, session == self.chatSession else { return }
            switch change {
            case let .chats(chats):
                self.cachedChats = chats
                self.chatsLoading = false
            case let .blocked(ids, reverse):
                self.chatBlocksReady.insert(reverse)
                if reverse { self.blockedByChatIDs = ids } else { self.blockedChatIDs = ids }
            case let .failure(error):
                self.resetChats()
                self.statusMessage = PawlyServiceMessage.key(for: error)
                return
            default: return
            }
            guard self.chatBlocksReady.count == 2 else { return }
            self.refreshVisibleChats()
            Task { [weak self] in
                guard let self, session == self.chatSession else { return }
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
        let token = messageSubscription
        messageListener = repository.observe(.messages(conversationID, limit), uid: uid) { [weak self] event in
            guard let self, token == self.messageSubscription else { return }
            guard self.uid == uid else { onUpdate(.failure(PawlyCommunityError.notSignedIn))
                return
            }
            switch event {
            case let .messages(messages, hasMore): onUpdate(.success((messages, hasMore)))
            case let .failure(error): onUpdate(.failure(error))
            default: break
            }
        }
    }

    func markRead(conversationID: String, messages: [PawlyChatMessage]) async {
        guard let uid, isVerified else { return }
        let prefix = uid + "/" + conversationID + "/"
        let ids = Set(messages.filter { $0.senderID != uid && !$0.readBy.contains(uid) }.map(\.id))
            .filter { !pendingReadReceipts.contains(prefix + $0) }
        guard !ids.isEmpty else { return }
        let keys = ids.map { prefix + $0 }
        pendingReadReceipts.formUnion(keys)
        defer { pendingReadReceipts.subtract(keys) }
        do {
            try await repository.markRead(conversationID: conversationID, ids: Array(ids), uid: uid)
            if self.uid == uid { await refreshUnreadMessageCounts() }
        } catch {
            if self.uid == uid { statusMessage = PawlyServiceMessage.key(for: error) }
        }
    }

    private func resetChats() {
        chatSession = UUID()
        unreadRequest = UUID()
        chatsListener?.remove()
        chatsListener = nil
        chatsLoading = false
        chatBlocksReady = []
        cachedChats = []
        chats = []
        blockedChatIDs = []
        blockedByChatIDs = []
    }

    func stopChats() {
        resetChats()
        stopNotifications()
    }

    func stopMessages() {
        messageSubscription = UUID()
        messageListener?.remove()
        messageListener = nil
    }

    func publish(
        text: String,
        petName: String,
        category: String,
        imageURL: String = "",
        videoURL: String = "",
        lostArea: CLLocationCoordinate2D? = nil,
        mention: String? = nil
    ) async throws -> String {
        try await repository.social.publish(
            text: text,
            petName: petName,
            category: category,
            imageURL: imageURL,
            videoURL: videoURL,
            lostArea: lostArea,
            mention: mention
        )
    }
    func editLostPost(_ original: PawlyFeedPost, text: String, pin: PawlyLostPinEdit,
                      media: (image: String, video: String)?) async throws -> PawlyFeedPost
    {
        try await repository.social.editLostPost(original, text: text, pin: pin, media: media)
    }
    func loadLostPetSubscription() async throws -> PawlyLostPetSubscription? {
        try await repository.social.loadLostPetSubscription()
    }
    func disableLostPetSubscription() async throws {
        try await repository.social.disableLostPetSubscription()
    }
    func saveLostPetSubscription(
        enabled: Bool,
        radiusKm: Int,
        latitude: Double,
        longitude: Double
    ) async throws {
        try await repository.social.saveLostPetSubscription(
            enabled: enabled,
            radiusKm: radiusKm,
            latitude: latitude,
            longitude: longitude
        )
    }
    func publishLostPetAlert(postID: String, dogName: String, coordinate: CLLocationCoordinate2D) async throws -> Int {
        try await repository.social.publishLostPetAlert(postID: postID, dogName: dogName, coordinate: coordinate)
    }
    func toggleLike(_ post: PawlyFeedPost) async throws {
        try await repository.social.toggleLike(post)
    }
    func listenComments(postID: String, threadID: String? = nil, limit: Int,
                        onUpdate: @escaping (Result<([PawlyFeedComment], Bool), Error>) -> Void)
        -> ListenerRegistration
    {
        repository.social.listenComments(postID: postID, threadID: threadID, limit: limit, onUpdate: onUpdate)
    }
    func comment(postID: String, id: String) async throws -> PawlyFeedComment? {
        try await repository.social.comment(postID: postID, id: id)
    }
    func addComment(postID: String, text: String, replyingTo target: PawlyFeedComment? = nil) async throws {
        try await repository.social.addComment(postID: postID, text: text, replyingTo: target)
    }
    func publicUser(_ id: String) async throws -> PawlyPublicUser? {
        try await repository.social.publicUser(id)
    }
    func searchUsers(_ query: String) async throws -> [PawlyPublicUser] {
        try await repository.social.searchUsers(query)
    }
    func setFollowing(_ user: PawlyPublicUser, follow shouldFollow: Bool) async throws {
        try await repository.social.setFollowing(user, follow: shouldFollow)
    }
    func blockUser(_ user: PawlyPublicUser) async throws {
        try await repository.social.blockUser(user)
    }
    func unblockUser(_ userID: String) async throws {
        try await repository.social.unblockUser(userID)
    }
    func loadBlockedUsers() async throws -> [PawlyBlockedUser] {
        try await repository.social.loadBlockedUsers()
    }
    func reportUser(_ user: PawlyPublicUser, reason: String) async throws {
        try await repository.social.reportUser(user, reason: reason)
    }
    func startConversation(username: String) async throws -> String {
        try await repository.social.startConversation(username: username)
    }
    func startConversation(userID other: String) async throws -> String {
        try await repository.social.startConversation(userID: other)
    }
    func sendMessage(
        conversationID: String,
        text: String,
        imageURL: String = "",
        videoURL: String = "",
        sharedProfileUID: String? = nil,
        messageID: String? = nil,
        file: (kind: String, data: Data)? = nil
    ) async throws {
        try await repository.social.sendMessage(
            conversationID: conversationID,
            text: text,
            imageURL: imageURL,
            videoURL: videoURL,
            sharedProfileUID: sharedProfileUID,
            messageID: messageID,
            file: file
        )
    }
    func privateFile(chat: String, message: PawlyChatMessage) async throws -> Data {
        try await repository.social.privateFile(chat: chat, message: message)
    }
}
