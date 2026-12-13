import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

private extension PawlyFeedComment {
    init(_ document: DocumentSnapshot) {
        let data = document.data() ?? [:]
        self.init(id: document.documentID, authorId: data["authorId"] as? String ?? "",
                  authorName: data["authorName"] as? String ?? "Pawly", text: data["text"] as? String ?? "",
                  createdAt: (data["createdAt"] as? Timestamp)?.dateValue(), threadID: data["threadId"] as? String,
                  replyToName: data["replyToName"] as? String, replyCount: data["replyCount"] as? Int ?? 0)
    }
}

extension FirestoreCommunityRepository: PawlySocialRepository {
    func feedPage(filter: PawlyFeedFilter, author: String?, after cursor: DocumentSnapshot?) async throws
        -> (posts: [PawlyFeedPost], next: DocumentSnapshot?)
    {
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        var query: Query = db.collection("posts")
        if let author {
            query = query.whereField("authorId", isEqualTo: author)
        } else if let term = PawlyFeedFilter.words(filter.query).max(by: { $0.count < $1.count }) {
            query = query.whereField("searchTokens", arrayContains: String(term.prefix(64)))
        }
        let size = 40
        query = query.order(by: filter.order.field, descending: filter.order != .oldest).limit(to: size + 1)
        if let cursor { query = query.start(afterDocument: cursor) }
        let result = try await query.getDocuments()
        try Task.checkCancellation()
        guard self.uid == uid else { throw PawlyCommunityError.notSignedIn }
        let page = result.documents.prefix(size)
        let posts = page.map { Self.feedPost($0, uid: uid) }
        return (posts, result.documents.count > size ? page.last : nil)
    }

    private func createActivityNotification(
        targetUID: String,
        type: String,
        relatedID: String = "",
        sourceEventID: String = ""
    ) async {
        guard let actorUID = uid, !targetUID.isEmpty, targetUID != actorUID else { return }

        let message: String
        let notificationID: String
        switch type {
        case "LIKE":
            message = "Le ha gustado tu publicación."
            notificationID = "LIKE-\(actorUID)-\(relatedID)"
        case "COMMENT":
            message = "Ha comentado tu publicación."
            notificationID = "COMMENT-\(actorUID)-\(sourceEventID)"
        case "FOLLOW":
            message = "Ha empezado a seguirte."
            notificationID = "FOLLOW-\(actorUID)-\(targetUID)"
        default:
            return
        }

        do {
            let actor = try await db.collection("users").document(actorUID).getDocument()
            let displayName = actor.get("displayName") as? String ?? ""
            let username = actor.get("username") as? String ?? ""
            let actorName = displayName.isEmpty ? (username.isEmpty ? "Usuario Pawly" : username) : displayName
            let notification = db.collection("users").document(targetUID)
                .collection("notifications").document(notificationID)
            try await notification.setData([
                "actorId": actorUID,
                "actorName": String(actorName.prefix(80)),
                "type": type,
                "message": message,
                "relatedId": String(relatedID.prefix(128)),
                "sourceEventId": String(sourceEventID.prefix(128)),
                "createdAt": FieldValue.serverTimestamp(),
                "read": false
            ])
            await PawlyPushDispatcher.send(
                type: type,
                recipientUID: targetUID,
                relatedID: String(relatedID.prefix(128)),
                sourceEventID: String(sourceEventID.prefix(128))
            )
        } catch {
            // The interaction is already committed. A notification failure is best-effort.
        }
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
        guard auth.currentUser?.isAnonymous == false else { throw PawlyCommunityError.notSignedIn }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count <= 2000,
              !clean.isEmpty || !imageURL.isEmpty || !videoURL.isEmpty else { throw PawlyCommunityError.invalidPost }
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        let profile = try await db.collection("users").document(uid).getDocument()
        let reference = db.collection("posts").document()
        var data: [String: Any] = [
            "authorId": uid,
            "authorName": profile.get("displayName") as? String ?? profile
                .get("username") as? String ?? "Usuario Pawly",
            "authorPhoto": profile.get("photoUrl") as? String ?? "", "dogName": String(petName.prefix(40)),
            "searchTokens": PawlyFeedFilter.tokens([
                clean,
                petName,
                profile.get("displayName") as? String ?? profile.get("username") as? String ?? "",
                category
            ]),
            "category": category, "text": clean, "imageUrl": imageURL, "videoUrl": videoURL, "likeCount": 0,
            "commentCount": 0,
            "likedBy": [String](), "createdAt": FieldValue.serverTimestamp()
        ]
        if category == "LOST", let point = lostArea, CLLocationCoordinate2DIsValid(point) {
            data["lostLatCell"] = Int((point.latitude * 100).rounded())
            data["lostLonCell"] = Int((point.longitude * 100).rounded())
        }
        let batch = db.batch()
        if let mention {
            guard isVerified, mention != uid else { throw PawlyCommunityError.verifyEmail }
            data["mentionUid"] = mention
            let notice = db.collection("users").document(mention).collection("notifications")
                .document("MENTION-" + reference.documentID)
            batch.setData(["actorId": uid, "actorName": data["authorName"] as? String ?? "Pawly", "type": "MENTION",
                           "message": "Te ha mencionado.", "relatedId": reference.documentID,
                           "sourceEventId": reference.documentID,
                           "createdAt": FieldValue.serverTimestamp(), "read": false], forDocument: notice)
        }
        if !isVerified {
            if !imageURL.isEmpty { data["imageAssetId"] = PawlyCloudinaryUploader.indexID(for: imageURL) }
            if !videoURL.isEmpty { data["videoAssetId"] = PawlyCloudinaryUploader.indexID(for: videoURL) }
            batch.setData(["postId": reference.documentID, "at": FieldValue.serverTimestamp()],
                          forDocument: db.collection("postPublishLimits").document(uid))
        }
        batch.setData(data, forDocument: reference)
        try await batch.commit()
        return reference.documentID
    }

    func editLostPost(_ original: PawlyFeedPost, text: String, pin: PawlyLostPinEdit,
                      media: (image: String, video: String)?) async throws -> PawlyFeedPost
    {
        try requireVerified()
        guard let uid, original.authorId == uid,
              original.category == "LOST" else { throw PawlyCommunityError.invalidPost }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 2000 else { throw PawlyCommunityError.invalidPost }
        let textEdited = clean != original.text
        let post = db.collection("posts").document(original.id)
        let alert = db.collection("lostPetAlerts").document(original.id)
        let result = try await db.pawlyTransaction(DocumentSnapshot.self) { transaction, failure -> Any? in
            do {
                let current = try transaction.getDocument(post)
                guard current.exists, current.get("authorId") as? String == uid,
                      current.get("category") as? String == "LOST" else
                {
                    throw PawlyCommunityError.invalidPost
                }
                let currentText = current.get("text") as? String ?? ""
                if textEdited && currentText != original
                    .text && currentText != clean { throw PawlyLostEditError.changed }
                var fields: [String: Any] = [:]
                if textEdited { fields["text"] = clean }
                if textEdited || current.get("searchTokens") == nil {
                    fields["searchTokens"] = PawlyFeedFilter.tokens([textEdited ? clean : currentText,
                                                                     current.get("authorName") as? String ?? "",
                                                                     current.get("dogName") as? String ?? "", "LOST"])
                }
                if let media {
                    let oldImage = current.get("imageUrl") as? String ?? "",
                        oldVideo = current.get("videoUrl") as? String ?? ""
                    guard (oldImage == original.imageURL && oldVideo == original.videoURL) ||
                        (oldImage == media.image && oldVideo == media.video) else { throw PawlyLostEditError.changed }
                    fields["imageUrl"] = media.image
                    fields["videoUrl"] = media.video
                    let url = media.image.isEmpty ? media.video : media.image
                    fields["lostMediaAssetId"] = url.isEmpty ? FieldValue.delete() as Any : PawlyCloudinaryUploader
                        .indexID(for: url)
                }
                if pin != .keep {
                    let priorLat = current.get("lostLatCell") as? Int, priorLon = current.get("lostLonCell") as? Int
                    let invalidated = current.get("lostAreaEdited") as? Bool ?? false
                    let samePin = priorLat == original.lostLatCell && priorLon == original
                        .lostLonCell && invalidated == original.areaChanged
                    guard (samePin && PawlyLostNoticeText.area(in: currentText) == original.publishedArea) ||
                        (pin.matches(priorLat, priorLon, invalidated: invalidated) && PawlyLostNoticeText
                            .area(in: currentText) == PawlyLostNoticeText.area(in: clean))
                    else { throw PawlyLostEditError.changed }
                    let existing = try transaction.getDocument(alert)
                    let latitude: Any = pin.latitude.map { $0 as Any } ?? FieldValue.delete()
                    let longitude: Any = pin.longitude.map { $0 as Any } ?? FieldValue.delete()
                    fields["lostLatCell"] = latitude
                    fields["lostLonCell"] = longitude
                    fields["lostAreaEdited"] = pin == .clear
                    if existing.get("status") as? String == "active" {
                        var change: [String: Any] = ["latCell": latitude, "lonCell": longitude]
                        if pin == .clear { change["status"] = "paused" }
                        transaction.updateData(change, forDocument: alert)
                    }
                }
                if !fields.isEmpty { transaction.updateData(fields, forDocument: post) }
                return current
            } catch {
                failure?.pointee = error as NSError
                return nil
            }
        }
        guard let snapshot = result else { throw PawlyCommunityError.invalidPost }
        var updated = Self.feedPost(snapshot, uid: uid)
        if textEdited { updated.text = clean }
        if let media { updated.imageURL = media.image
            updated.videoURL = media.video
        }
        if pin != .keep {
            updated.areaChanged = pin == .clear
            updated.lostLatCell = pin.latitude
            updated.lostLonCell = pin.longitude
        }
        return updated
    }

    func loadLostPetSubscription() async throws -> PawlyLostPetSubscription? {
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        let document = try await db.collection("lostPetSubscriptions").document(uid).getDocument()
        guard document.exists,
              let latCell = document.get("latCell") as? NSNumber,
              let lonCell = document.get("lonCell") as? NSNumber else { return nil }
        return PawlyLostPetSubscription(
            updatedAt: (document.get("updatedAt") as? Timestamp)?.dateValue(),
            enabled: document.get("enabled") as? Bool ?? false,
            radiusKm: document.get("radiusKm") as? Int ?? 10,
            latitude: latCell.doubleValue / 100,
            longitude: lonCell.doubleValue / 100
        )
    }

    func disableLostPetSubscription() async throws {
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        try await db.collection("lostPetSubscriptions").document(uid).delete()
    }

    func saveLostPetSubscription(
        enabled: Bool,
        radiusKm: Int,
        latitude: Double,
        longitude: Double
    ) async throws {
        guard [5, 10, 20, 30, 50, 100].contains(radiusKm),
              (-90 ... 90).contains(latitude), (-180 ... 180).contains(longitude) else
        {
            throw PawlyLostPetError.invalidSubscription
        }
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        try await db.collection("lostPetSubscriptions").document(uid).setData([
            "uid": uid,
            "enabled": enabled,
            "radiusKm": radiusKm,
            "latCell": Int((latitude * 100).rounded()),
            "lonCell": Int((longitude * 100).rounded()),
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    func publishLostPetAlert(postID: String, dogName: String, coordinate: CLLocationCoordinate2D) async throws -> Int {
        try requireVerified()
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        guard (-90 ... 90).contains(coordinate.latitude), (-180 ... 180).contains(coordinate.longitude),
              !postID.isEmpty, postID.count <= 128 else
        {
            throw PawlyLostPetError.invalidLocation
        }
        try await db.collection("lostPetAlerts").document(postID).setData([
            "postId": postID,
            "authorUid": uid,
            "dogName": String(dogName.prefix(40)),
            "latCell": Int((coordinate.latitude * 100).rounded()),
            "lonCell": Int((coordinate.longitude * 100).rounded()),
            "status": "active",
            "createdAt": FieldValue.serverTimestamp()
        ])
        return try await PawlyBackendClient.dispatchLostPetAlert(alertID: postID)
    }
    func toggleLike(_ post: PawlyFeedPost) async throws {
        try requireVerified()
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        let ref = db.collection("posts").document(post.id)
        if post.likedByMe {
            try await ref.updateData([
                "likedBy": FieldValue.arrayRemove([uid]),
                "likeCount": FieldValue.increment(Int64(-1))
            ])
        } else {
            try await ref.updateData([
                "likedBy": FieldValue.arrayUnion([uid]),
                "likeCount": FieldValue.increment(Int64(1))
            ])
            await createActivityNotification(targetUID: post.authorId, type: "LIKE",
                                             relatedID: post.id, sourceEventID: post.id)
        }
    }
    func listenComments(postID: String, threadID: String? = nil, limit: Int,
                        onUpdate: @escaping (Result<([PawlyFeedComment], Bool), Error>) -> Void)
        -> ListenerRegistration
    {
        var query: Query = db.collection("posts").document(postID).collection("comments")
        if let threadID { query = query.whereField("threadId", isEqualTo: threadID) }
        return query.order(by: "createdAt").limit(to: limit + 1).addSnapshotListener { snapshot, error in
            if let error { onUpdate(.failure(error))
                return
            }
            guard let docs = snapshot?.documents else { return }
            onUpdate(.success((docs.prefix(limit).map { PawlyFeedComment($0) }, docs.count > limit)))
        }
    }
    func comment(postID: String, id: String) async throws -> PawlyFeedComment? {
        let document = try await db.collection("posts").document(postID).collection("comments").document(id)
            .getDocument()
        return document.exists ? PawlyFeedComment(document) : nil
    }
    func addComment(postID: String, text: String, replyingTo target: PawlyFeedComment? = nil) async throws {
        try requireVerified()
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 1000, let uid else {
            throw PawlyCommunityError.invalidComment
        }
        let profile = try await db.collection("users").document(uid).getDocument()
        let post = db.collection("posts").document(postID)
        let postSnapshot = try await post.getDocument()
        guard let postAuthorID = postSnapshot.get("authorId") as? String else {
            throw PawlyCommunityError.userNotFound
        }
        let comment = post.collection("comments").document()
        let batch = db.batch()
        var fields: [String: Any] = [
            "authorId": uid, "authorName": profile.get("displayName") as? String ?? "Usuario Pawly",
            "text": clean, "createdAt": FieldValue.serverTimestamp()
        ]
        if let target {
            let root = target.threadID ?? target.id
            fields["threadId"] = root
            fields["replyToId"] = target.id
            fields["replyToAuthorId"] = target.authorId
            fields["replyToName"] = target.authorName
            batch.updateData(["replyCount": FieldValue.increment(Int64(1)), "lastReplyId": comment.documentID],
                             forDocument: post.collection("comments").document(root))
        }
        batch.setData(fields, forDocument: comment)
        batch.updateData([
            "commentCount": FieldValue.increment(Int64(1)),
            "lastCommentId": comment.documentID
        ], forDocument: post)
        if let target, target.authorId != uid {
            let name = [profile.get("displayName"), profile.get("username")].compactMap { $0 as? String }
                .first { !$0.isEmpty && $0.count <= 80 }
            if let name {
                let inbox = db.collection("users").document(target.authorId).collection("notifications")
                let notice = inbox.document("COMMENT-\(uid)-\(comment.documentID)")
                batch.setData(["actorId": uid, "actorName": name, "type": "COMMENT",
                               "message": "Ha respondido a tu comentario.", "relatedId": postID,
                               "sourceEventId": comment.documentID, "createdAt": FieldValue.serverTimestamp(),
                               "read": false],
                              forDocument: notice)
            }
        }
        try await batch.commit()
        if let target {
            if target.authorId != uid {
                await PawlyPushDispatcher.send(
                    type: "COMMENT",
                    recipientUID: target.authorId,
                    relatedID: postID,
                    sourceEventID: comment.documentID
                )
            }
        } else {
            await createActivityNotification(
                targetUID: postAuthorID,
                type: "COMMENT",
                relatedID: postID,
                sourceEventID: comment.documentID
            )
        }
    }
    func publicUser(_ id: String) async throws -> PawlyPublicUser? {
        guard let me = uid, !id.isEmpty else { throw PawlyCommunityError.notSignedIn }
        let document = try await db.collection("users").document(id).getDocument()
        guard let fields = document.data(), fields["isPublic"] as? Bool == true || id == me else { return nil }
        let following = try await db.collection("users").document(me).collection("following").document(id).getDocument()
        return publicUser(id: id, fields: fields, following: following.exists)
    }

    private func publicUser(id: String, fields: [String: Any], following: Bool) -> PawlyPublicUser {
        let username = fields["username"] as? String ?? ""
        return PawlyPublicUser(id: id, username: username, displayName: fields["displayName"] as? String ?? username,
                               bio: fields["bio"] as? String ?? "", photoURL: fields["photoUrl"] as? String ?? "",
                               followersCount: fields["followersCount"] as? Int ?? 0, following: following)
    }

    func searchUsers(_ query: String) async throws -> [PawlyPublicUser] {
        guard let me = uid else { throw PawlyCommunityError.notSignedIn }
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
            .lowercased()
        guard clean.count >= 2 else { return [] }
        let docs = try await db.collection("users").whereField("isPublic", isEqualTo: true).order(by: "usernameLower")
            .start(at: [clean]).end(at: [clean + "\u{f8ff}"]).limit(to: 20).getDocuments()
        let blockedDocs = try await db.collection("users").document(me).collection("blocked").getDocuments()
        let blockedByDocs = try await db.collection("users").document(me).collection("blockedBy").getDocuments()
        let blockedIDs = Set(blockedDocs.documents.map { $0.documentID })
            .union(blockedByDocs.documents.map { $0.documentID })
        var results: [PawlyPublicUser] = []
        for d in docs.documents where d.documentID != me && !blockedIDs.contains(d.documentID) {
            let x = d.data(),
                following = try await db.collection("users").document(me).collection("following").document(d.documentID)
                .getDocument()
            results.append(publicUser(id: d.documentID, fields: x, following: following.exists))
        }
        return results
    }
    func setFollowing(_ user: PawlyPublicUser, follow shouldFollow: Bool) async throws {
        try requireVerified()
        guard let me = uid, me != user.id else { throw PawlyCommunityError.notParticipant }
        let myFollowing = db.collection("users").document(me).collection("following").document(user.id)
        let theirFollower = db.collection("users").document(user.id).collection("followers").document(me)
        let myProfile = db.collection("users").document(me), theirProfile = db.collection("users").document(user.id)
        let existing = try await myFollowing.getDocument()
        if existing.exists == shouldFollow { return }
        let myBlock = try await db.collection("users").document(me).collection("blocked").document(user.id)
            .getDocument()
        let theirBlock = try await db.collection("users").document(user.id).collection("blocked").document(me)
            .getDocument()
        guard !myBlock.exists && !theirBlock.exists else { throw PawlyCommunityError.blocked }
        let batch = db.batch()
        if shouldFollow {
            batch.setData(["uid": user.id, "createdAt": FieldValue.serverTimestamp()], forDocument: myFollowing)
            batch.setData(["uid": me, "createdAt": FieldValue.serverTimestamp()], forDocument: theirFollower)
            batch.updateData([
                "followingCount": FieldValue.increment(Int64(1)),
                "lastFollowingChangeUid": user.id
            ], forDocument: myProfile)
            batch.updateData(["followersCount": FieldValue.increment(Int64(1))], forDocument: theirProfile)
        } else {
            batch.deleteDocument(myFollowing)
            batch.deleteDocument(theirFollower)
            batch.updateData([
                "followingCount": FieldValue.increment(Int64(-1)),
                "lastFollowingChangeUid": user.id
            ], forDocument: myProfile)
            batch.updateData(["followersCount": FieldValue.increment(Int64(-1))], forDocument: theirProfile)
        }
        try await batch.commit()
        if shouldFollow {
            await createActivityNotification(targetUID: user.id, type: "FOLLOW")
        }
    }
    func blockUser(_ user: PawlyPublicUser) async throws {
        try requireVerified()
        guard let me = uid, me != user.id else { throw PawlyCommunityError.notParticipant }

        let meRef = db.collection("users").document(me)
        let otherRef = db.collection("users").document(user.id)
        let myFollowing = meRef.collection("following").document(user.id)
        let theirFollowing = otherRef.collection("following").document(me)
        let myFollower = meRef.collection("followers").document(user.id)
        let theirFollower = otherRef.collection("followers").document(me)
        let myBlocked = meRef.collection("blocked").document(user.id)
        let theirBlockedBy = otherRef.collection("blockedBy").document(me)

        // Read relationship state first, then apply the privacy change and remove
        // both sides of any follow relationship in one atomic batch.
        let myFollowingSnapshot = try await myFollowing.getDocument()
        let theirFollowingSnapshot = try await theirFollowing.getDocument()
        let iFollow = myFollowingSnapshot.exists
        let theyFollow = theirFollowingSnapshot.exists

        let batch = db.batch()
        batch.setData([
            "uid": user.id,
            "username": user.username,
            "displayName": user.displayName,
            "createdAt": FieldValue.serverTimestamp()
        ], forDocument: myBlocked)
        batch.setData([
            "uid": me,
            "createdAt": FieldValue.serverTimestamp()
        ], forDocument: theirBlockedBy)

        var otherProfileChanges: [String: Any] = [:]
        var ownChanges: [String: Any] = [:]
        if iFollow {
            batch.deleteDocument(myFollowing)
            batch.deleteDocument(theirFollower)
            ownChanges["followingCount"] = FieldValue.increment(Int64(-1))
            ownChanges["lastFollowingChangeUid"] = user.id
            otherProfileChanges["followersCount"] = FieldValue.increment(Int64(-1))
        }
        if theyFollow {
            batch.deleteDocument(theirFollowing)
            batch.deleteDocument(myFollower)
            otherProfileChanges["followingCount"] = FieldValue.increment(Int64(-1))
            ownChanges["followersCount"] = FieldValue.increment(Int64(-1))
            ownChanges["lastBlockedUid"] = user.id
        }
        if !otherProfileChanges.isEmpty {
            batch.updateData(otherProfileChanges, forDocument: otherRef)
        }
        if !ownChanges.isEmpty { batch.updateData(ownChanges, forDocument: meRef) }
        try await batch.commit()
    }

    func unblockUser(_ userID: String) async throws {
        guard let me = uid, me != userID else { throw PawlyCommunityError.notParticipant }
        let batch = db.batch()
        batch.deleteDocument(db.collection("users").document(me).collection("blocked").document(userID))
        batch.deleteDocument(db.collection("users").document(userID).collection("blockedBy").document(me))
        try await batch.commit()
    }

    func loadBlockedUsers() async throws -> [PawlyBlockedUser] {
        guard let me = uid else { throw PawlyCommunityError.notSignedIn }
        let snapshot = try await db.collection("users").document(me).collection("blocked").getDocuments()
        return snapshot.documents.map { document in
            PawlyBlockedUser(
                id: document.documentID,
                username: document.get("username") as? String ?? "",
                displayName: document.get("displayName") as? String ?? "Usuario"
            )
        }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
    func reportUser(_ user: PawlyPublicUser, reason: String) async throws {
        try requireVerified()
        guard let me = uid else { throw PawlyCommunityError.notSignedIn }
        let clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 500 else { throw PawlyCommunityError.invalidComment }
        try await db.collection("reports").addDocument(data: [
            "reporterId": me, "targetId": user.id, "targetType": "user",
            "reason": clean, "status": "open", "createdAt": FieldValue.serverTimestamp()
        ])
    }

    func startConversation(username: String) async throws -> String {
        try requireVerified()
        guard let me = uid else { throw PawlyCommunityError.notSignedIn }
        let clean = username.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
            .lowercased()
        let usernameDoc = try await db.collection("usernames").document(clean).getDocument()
        guard let other = usernameDoc.get("uid") as? String, other != me else { throw PawlyCommunityError.userNotFound }
        return try await startConversation(userID: other)
    }
    func startConversation(userID other: String) async throws -> String {
        try requireVerified()
        guard let me = uid, other != me, !other.isEmpty else { throw PawlyCommunityError.userNotFound }
        let otherProfile = try await db.collection("users").document(other).getDocument()
        guard otherProfile.exists,
              otherProfile.get("isPublic") as? Bool != false else { throw PawlyCommunityError.userNotFound }
        let a = try await db.collection("users").document(me).collection("blocked").document(other).getDocument()
        let b = try await db.collection("users").document(other).collection("blocked").document(me).getDocument()
        guard !a.exists,!b.exists else { throw PawlyCommunityError.blocked }
        let ids = [me, other].sorted(), cid = ids.joined(separator: "_"),
            ref = db.collection("conversations").document(cid)
        let existing = try await ref.getDocument()
        if !existing.exists {
            let mine = try await db.collection("users").document(me).getDocument()
            let myName = mine.get("displayName") as? String ?? ""
            let otherName = otherProfile.get("displayName") as? String ?? ""
            let myPhoto = mine.get("photoUrl") as? String ?? ""
            let otherPhoto = otherProfile.get("photoUrl") as? String ?? ""
            guard !myName.isEmpty, !otherName.isEmpty else { throw PawlyCommunityError.userNotFound }
            try await ref.setData([
                "participants": ids,
                "participantNames": [me: myName, other: otherName],
                "participantPhotos": [me: myPhoto, other: otherPhoto],
                "updatedAt": FieldValue.serverTimestamp()
            ])
        }
        return cid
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
        try requireVerified()
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count <= 2000,!clean.isEmpty || !imageURL.isEmpty || !videoURL.isEmpty || file != nil,
              imageURL.isEmpty || videoURL.isEmpty else { throw PawlyCommunityError.invalidMessage }
        let ref = db.collection("conversations").document(conversationID), conv = try await ref.getDocument()
        let participants = conv.get("participants") as? [String] ?? []
        guard participants.contains(uid), participants.count == 2 else { throw PawlyCommunityError.notParticipant }
        let other = participants.first(where: { $0 != uid })!
        let a = try await db.collection("users").document(uid).collection("blocked").document(other).getDocument()
        let b = try await db.collection("users").document(other).collection("blocked").document(uid).getDocument()
        guard !a.exists,!b.exists else { throw PawlyCommunityError.blocked }
        let messages = ref.collection("messages")
        let msg = messageID.map { messages.document($0) } ?? messages.document(uid + "-" + UUID().uuidString)
        if messageID != nil {
            let previous = try await msg.getDocument()
            if previous.exists {
                guard previous.get("senderId") as? String == uid,
                      previous.get("sharedProfileUid") as? String == sharedProfileUID
                else { throw PawlyCommunityError.invalidMessage }
                return
            }
        }
        var fields: [String: Any] = [
            "senderId": uid,
            "text": clean,
            "imageUrl": imageURL,
            "videoUrl": videoURL,
            "readBy": [uid],
            "createdAt": FieldValue.serverTimestamp()
        ]
        if let sharedProfileUID { fields["sharedProfileUid"] = sharedProfileUID }
        let batch = db.batch()
        var staged: [DocumentReference] = []
        if let file {
            let chunk = 512 * 1024
            let count = (file.data.count + chunk - 1) / chunk
            guard (1 ... 80).contains(count) else { throw PawlyMediaError.videoTooLarge }
            fields["fileKind"] = file.kind
            fields["partCount"] = count
            do {
                for first in stride(from: 0, to: count, by: 8) {
                    let group = db.batch()
                    for index in first ..< min(count, first + 8) {
                        let part = msg.collection("privateParts").document(String(index))
                        let data = file.data.subdata(in: index * chunk ..< min(file.data.count, (index + 1) * chunk))
                        group.setData(
                            ["bytes": data, "owner": uid, "nonce": String(msg.documentID.suffix(36))],
                            forDocument: part
                        )
                        staged.append(part)
                    }
                    try await group.commit()
                }
            } catch {
                await discardParts(staged)
                throw error
            }
        }
        batch.setData(fields, forDocument: msg)
        let preview: String
        if let file, clean == "📎" {
            preview = file.kind == "jpg" ? "📷" : "🎥"
        } else {
            preview = clean.isEmpty ? (videoURL.isEmpty ? "📷" : "🎥") : String(clean.prefix(120))
        }
        batch.updateData(["lastMessage": preview, "updatedAt": FieldValue.serverTimestamp()], forDocument: ref)
        do {
            try await batch.commit()
        } catch {
            await discardParts(staged)
            throw error
        }
        Task {
            await PawlyPushDispatcher.send(
                type: "MESSAGE",
                recipientUID: other,
                relatedID: conversationID,
                sourceEventID: msg.documentID
            )
        }
    }
    private func discardParts(_ refs: [DocumentReference]) async {
        guard !refs.isEmpty else { return }
        let batch = db.batch()
        for ref in refs { batch.deleteDocument(ref) }
        try? await batch.commit()
    }

    func privateFile(chat: String, message: PawlyChatMessage) async throws -> Data {
        guard (1 ... 80).contains(message.partCount) else { throw PawlyCommunityError.invalidMessage }
        let parts = db.collection("conversations").document(chat).collection("messages").document(message.id)
            .collection("privateParts")
        var file = Data()
        for index in 0 ..< message.partCount {
            try Task.checkCancellation()
            let part = try await parts.document(String(index)).getDocument(source: .server)
            guard let bytes = part.get("bytes") as? Data,
                  bytes.count <= 524288 else { throw PawlyCommunityError.invalidMessage }
            file.append(bytes)
        }
        return file
    }
}
