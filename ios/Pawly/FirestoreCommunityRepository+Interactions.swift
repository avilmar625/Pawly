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

extension FirestoreCommunityRepository {
    func createActivityNotification(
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
}
