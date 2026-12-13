import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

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
}
