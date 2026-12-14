import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyInvitationRepository {
    func migrateLegacyCollection(
        from source: CollectionReference,
        to destination: CollectionReference,
        maximumDocuments: Int = 450
    ) async throws {
        let sourceSnapshot = try await source.limit(to: maximumDocuments + 1).getDocuments()
        guard sourceSnapshot.documents.count <= maximumDocuments else {
            throw PawlyStoreError.tooManyLegacyCareRecords
        }
        guard !sourceSnapshot.documents.isEmpty else { return }

        // Check every destination ID rather than sampling the first 451 records.
        // This guarantees that an older shared record is never overwritten just
        // because it happened to be outside a limited destination query.
        var missing: [QueryDocumentSnapshot] = []
        for document in sourceSnapshot.documents {
            let destinationSnapshot = try await destination.document(document.documentID).getDocument()
            if !destinationSnapshot.exists { missing.append(document) }
        }
        guard !missing.isEmpty else { return }
        let batch = db.batch()
        for document in missing {
            batch.setData(document.data(), forDocument: destination.document(document.documentID))
        }
        try await batch.commit()
    }

    func sharedRoot(_ pet: PawlyPet) throws -> DocumentReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        return db.collection("sharedPets").document("\(pet.ownerUID ?? uid)_\(pet.id)")
    }
    func ensureSharedPet(_ pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard Auth.auth().currentUser?.isEmailVerified == true else { throw PawlyStoreError.verifyEmail }
        let root = try sharedRoot(pet)
        if pet.ownerUID != nil {
            let member = try await root.collection("members").document(uid).getDocument()
            guard member.exists else { throw PawlyStoreError.noSharedAccess }
            return
        }
        // A second screen must not read the owner membership before the first batch commits.
        let id = root.documentID
        if let pending = Self.preparingPets[id] {
            try await pending.value
        } else {
            let pending = Task { @MainActor in
                try await self.prepareOwnedPet(pet, root: root, uid: uid)
            }
            Self.preparingPets[id] = pending
            defer { Self.preparingPets[id] = nil }
            try await pending.value
        }
        guard self.uid == uid else { throw PawlyStoreError.notSignedIn }
    }

    private static var preparingPets: [String: Task<Void, Error>] = [:]

    private func prepareOwnedPet(_ pet: PawlyPet, root: DocumentReference, uid: String) async throws {
        guard self.uid == uid else { throw PawlyStoreError.notSignedIn }
        let existing = try await root.getDocument()
        if !existing.exists {
            let profile = try await db.collection("users").document(uid).getDocument()
            let name = profile.get("displayName") as? String ?? profile.get("username") as? String ?? "Propietario"
            let username = profile.get("username") as? String ?? ""
            guard self.uid == uid else { throw PawlyStoreError.notSignedIn }
            let batch = db.batch()
            batch.setData(["id": root.documentID, "petId": pet.id, "name": pet.name, "ownerUid": uid,
                           "createdAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()],
                          forDocument: root)
            batch.setData(["uid": uid, "role": "owner", "displayName": name, "username": username,
                           "joinedAt": FieldValue.serverTimestamp()],
                          forDocument: root.collection("members").document(uid))
            batch.setData(
                ["petId": pet.id, "name": pet.name, "photoUrl": pet.photoURL.isEmpty ? NSNull() : pet.photoURL as Any,
                 "updatedAt": FieldValue.serverTimestamp()],
                forDocument: root.collection("profile").document("current")
            )
            do {
                try await batch.commit()
            } catch let failure as NSError
                where failure.domain == FirestoreErrorDomain && failure.code == FirestoreErrorCode.permissionDenied
                .rawValue
            {
                // A concurrent first use from care or diary may have created the same owner membership.
                // Rules reject replacing it. Only accept that outcome after checking the server.
                guard let current = try? await root.getDocument(source: .server),
                      current.get("ownerUid") as? String == uid, current.get("petId") as? String == pet.id,
                      let owner = try? await root.collection("members").document(uid).getDocument(source: .server),
                      owner.get("uid") as? String == uid, owner.get("role") as? String == "owner",
                      Auth.auth().currentUser?.uid == uid
                else { throw failure }
            }
        } else {
            let member = try await root.collection("members").document(uid).getDocument()
            if !member.exists { throw PawlyStoreError.noSharedAccess }
        }
    }
    func invite(_ username: String, role: String, pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard pet.ownerUID == nil else { throw PawlyStoreError.noSharedAccess }
        guard Auth.auth().currentUser?.isEmailVerified == true else { throw PawlyStoreError.verifyEmail }
        guard role == "editor" || role == "reader" else { throw PawlyStoreError.invalidTask }
        try await ensureSharedPet(pet)
        let root = try sharedRoot(pet)
        let key = username.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
            .lowercased()
        guard key.range(of: "^[a-z0-9_.]{3,24}$", options: .regularExpression) != nil
        else { throw PawlyStoreError.invalidUsername }
        let usernameDoc = try await db.collection("usernames").document(key).getDocument()
        guard let invitee = usernameDoc.get("uid") as? String,
              invitee != uid else { throw PawlyStoreError.invalidInvitee }
        let member = try await root.collection("members").document(invitee).getDocument()
        guard !member.exists else { throw PawlyStoreError.alreadyMember }
        let pending = try await db.collection("petInvitations").whereField("sharedPetId", isEqualTo: root.documentID)
            .whereField("ownerUid", isEqualTo: uid)
            .whereField("inviteeUid", isEqualTo: invitee).whereField("status", isEqualTo: "pending").limit(to: 1)
            .getDocuments()
        guard pending.isEmpty else { throw PawlyStoreError.invitationPending }
        let owner = try await db.collection("users").document(uid).getDocument()
        try await db.collection("petInvitations").document(UUID().uuidString).setData([
            "sharedPetId": root.documentID, "petName": pet.name, "ownerUid": uid,
            "ownerName": owner.get("displayName") as? String ?? owner.get("username") as? String ?? "Usuario Pawly",
            "inviteeUid": invitee, "inviteeUsername": key, "role": role, "status": "pending",
            "createdAt": FieldValue.serverTimestamp()
        ])
    }
    func pendingInvitations() async throws -> [PawlyPetInvitation] {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let docs = try await db.collection("petInvitations").whereField("inviteeUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "pending").limit(to: 30).getDocuments()
        return docs.documents.map { d in
            PawlyPetInvitation(id: d.documentID, sharedPetID: d.get("sharedPetId") as? String ?? "",
                               petName: d.get("petName") as? String ?? "Mascota",
                               ownerName: d.get("ownerName") as? String ?? "Usuario Pawly",
                               ownerUID: d.get("ownerUid") as? String ?? "", role: d.get("role") as? String ?? "editor")
        }
    }
    func respondToInvitation(_ invitation: PawlyPetInvitation, accept: Bool) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard Auth.auth().currentUser?.isEmailVerified == true else { throw PawlyStoreError.verifyEmail }
        let invitationRef = db.collection("petInvitations").document(invitation.id)
        let profile = try await db.collection("users").document(uid).getDocument()
        let memberRef = db.collection("sharedPets").document(invitation.sharedPetID).collection("members").document(uid)
        let batch = db.batch()
        if accept {
            batch.setData(["uid": uid, "role": invitation.role, "invitationId": invitation.id,
                           "displayName": profile.get("displayName") as? String ?? profile
                               .get("username") as? String ?? "Cuidador",
                           "username": profile.get("username") as? String ?? "",
                           "joinedAt": FieldValue.serverTimestamp()], forDocument: memberRef)
        }
        batch.updateData(
            ["status": accept ? "accepted" : "declined", "respondedAt": FieldValue.serverTimestamp()],
            forDocument: invitationRef
        )
        try await batch.commit()
    }
}
