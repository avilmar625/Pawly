import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

extension FirestoreCommunityRepository {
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
