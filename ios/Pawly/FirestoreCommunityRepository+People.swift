import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

extension FirestoreCommunityRepository {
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
}
