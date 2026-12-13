import Foundation
import FirebaseAuth
import FirebaseFirestore

final class PawlyObservation {
    private var cancel: (() -> Void)?
    init(_ cancel: @escaping () -> Void) { self.cancel = cancel }
    func remove() {
        cancel?()
        cancel = nil
    }
    deinit { cancel?() }
}

struct PawlyPetSelection {
    let id: String?
    let name: String?
}

enum PawlyPetEvent {
    case owned([PawlyPet])
    case selection(PawlyPetSelection)
    case invitations
    case failure(Error)
}

@MainActor protocol PawlyPetRepository: AnyObject {
    var uid: String? { get }
    var care: any PawlyCareRepository { get }
    func loadProfiles(uid: String) async throws -> [PawlyPet]
    func loadSelection(uid: String) async -> PawlyPetSelection
    func saveSelection(
        _ pet: PawlyPet,
        names: [String],
        uid: String,
        onError: @escaping @MainActor @Sendable (Error) -> Void
    )
    func insert(_ pet: PawlyPet) async throws
    func update(_ pet: PawlyPet) async throws
    func delete(_ pet: PawlyPet) async throws
    func observe(uid: String, receive: @escaping (PawlyPetEvent) -> Void) -> PawlyObservation
    func observeProfile(key: String, receive: @escaping (String?, String?) -> Void) -> PawlyObservation
}

struct PawlyDiaryCursor {
    let document: DocumentSnapshot
    let sortField: String
}
struct PawlyCareCursor {
    let timestamp: Timestamp
    let id: String
}

struct PawlyGalleryCursor {
    let document: DocumentSnapshot
}

struct PawlyGalleryPage {
    let entries: [(PawlyMediaItem, Date)]
    let next: PawlyGalleryCursor?
}

@MainActor protocol PawlyCareRepository {
    func enableSharedCareSync(for pet: PawlyPet) async throws
    func invite(_ username: String, role: String, pet: PawlyPet) async throws
    func loadCareLogs(_ pet: PawlyPet, limit: Int) async throws -> [PawlyCareLogEntry]
    func carePage(_ pet: PawlyPet, after: PawlyCareCursor?, limit: Int) async throws
        -> (rows: [PawlyCareLogEntry], next: PawlyCareCursor?)
    func dailyCareChanges(_ pet: PawlyPet,
                          interval: DateInterval) async throws -> AsyncThrowingStream<[PawlyCareLogEntry], Error>
    func logCareAction(
        pet: PawlyPet,
        taskTitle: String,
        action: String,
        note: String,
        distanceKm: Double?,
        description: String,
        walker: String,
        photoURLs: [String],
        mapURL: String, videoURL: String
    ) async throws -> PawlyCareLogEntry
    func deleteCareLog(_ id: String, pet: PawlyPet) async throws
    func loadPassport(_ pet: PawlyPet) async throws -> [PawlyPassportEntry]
    func savePassport(_ e: PawlyPassportEntry, pet: PawlyPet) async throws
    func deletePassport(_ id: String, pet: PawlyPet) async throws
    func loadTasks(_ pet: PawlyPet) async throws -> [PawlyCareTask]
    func taskChanges(_ pet: PawlyPet) async throws -> AsyncThrowingStream<[PawlyCareTask], Error>
    func saveTasks(_ tasks: [PawlyCareTask], pet: PawlyPet) async throws
    func routineChecks(pet: PawlyPet, taskIDs: [String],
                       day: String) throws -> AsyncThrowingStream<Set<String>, Error>
    func setRoutine(_ task: PawlyCareTask, completed: Bool, day: String, pet: PawlyPet) async throws
    func deleteTask(_ id: String, pet: PawlyPet) async throws
    func ensureSharedPet(_ pet: PawlyPet) async throws
    func pendingInvitations() async throws -> [PawlyPetInvitation]
    func respondToInvitation(_ invitation: PawlyPetInvitation, accept: Bool) async throws
    func loadDiary(_ pet: PawlyPet) async throws -> [PawlyDiaryEntry]
    func diaryPage(_ pet: PawlyPet, after: PawlyDiaryCursor?, limit: Int) async throws
        -> (rows: [PawlyDiaryEntry], next: PawlyDiaryCursor?)
    func addDiaryEntry(_ text: String, pet: PawlyPet) async throws
    func galleryPage(_ pet: PawlyPet, newest: Bool, after cursor: PawlyGalleryCursor?) async throws -> PawlyGalleryPage
    func addGalleryMedia(_ pet: PawlyPet, image: String, video: String) async throws
    func deleteDiaryEntry(_ id: String, pet: PawlyPet) async throws
}

@MainActor final class FirestorePetRepository: PawlyPetRepository {
    let db = Firestore.firestore()
    var uid: String? { Auth.auth().currentUser?.uid }
    var care: any PawlyCareRepository { self }

    func observe(uid: String, receive: @escaping (PawlyPetEvent) -> Void) -> PawlyObservation {
        let user = db.collection("users").document(uid)
        var listeners = [user.addSnapshotListener { [weak self] snapshot, error in
            if let error { receive(.failure(error))
                return
            }
            guard let self, let snapshot else { return }
            receive(.owned(self.decodeOwnedPets(snapshot.data()?["dogProfiles"] as? [[String: Any]] ?? [])))
        }]
        listeners.append(user.collection("privateData").document("home").addSnapshotListener { snapshot, error in
            if let error { receive(.failure(error))
                return
            }
            guard let snapshot, snapshot.exists else { return }
            receive(.selection(PawlyPetSelection(id: snapshot.get("selectedPetId") as? String,
                                                 name: snapshot.get("dogName") as? String)))
        })
        if Auth.auth().currentUser?.isEmailVerified == true {
            listeners.append(db.collection("petInvitations")
                .whereField("inviteeUid", isEqualTo: uid)
                .whereField("status", isEqualTo: "accepted")
                .addSnapshotListener { _, error in
                    if let error { receive(.failure(error))
                        return
                    }
                    receive(.invitations)
                })
        }
        return PawlyObservation { listeners.forEach { $0.remove() } }
    }

    func observeProfile(key: String, receive: @escaping (String?, String?) -> Void) -> PawlyObservation {
        let listener = db.collection("sharedPets").document(key).collection("profile").document("current")
            .addSnapshotListener { snapshot, error in
                guard let snapshot, error == nil, snapshot.exists else { return }
                receive(snapshot.get("name") as? String, snapshot.get("photoUrl") as? String)
            }
        return PawlyObservation { listener.remove() }
    }

    private func decodeOwnedPets(_ raw: [[String: Any]]) -> [PawlyPet] {
        raw.compactMap { item -> PawlyPet? in
            guard let id = item["id"] as? String, let name = item["name"] as? String else { return nil }
            return PawlyPet(id: id, name: name, breed: item["breed"] as? String ?? "",
                            age: item["age"] as? String ?? "", description: item["description"] as? String ?? "",
                            photoURL: item["photoUrl"] as? String ?? "", species: item["species"] as? String ?? "Perro",
                            isShared: item["isShared"] as? Bool ?? false)
        }
    }

    private func updateOwnedPetProfiles(
        _ transform: @escaping ([[String: Any]]) throws -> [[String: Any]]
    ) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let userRef = db.collection("users").document(uid)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            db.runTransaction({ transaction, errorPointer -> Any? in
                do {
                    let snapshot = try transaction.getDocument(userRef)
                    let current = snapshot.data()?["dogProfiles"] as? [[String: Any]] ?? []
                    transaction.updateData(["dogProfiles": try transform(current)], forDocument: userRef)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }, completion: { _, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            })
        }
    }

    func saveSelection(
        _ pet: PawlyPet,
        names: [String],
        uid: String,
        onError: @escaping @MainActor @Sendable (Error) -> Void
    ) {
        db.collection("users").document(uid).collection("privateData").document("home").setData([
            "dogName": pet.name,
            "dogProfiles": names,
            "selectedPetId": pet.id,
            "updatedAt": FieldValue.serverTimestamp()
        ], merge: true) { error in
            if let error { Task { @MainActor in
                onError(error)
            } }
        }
    }

    func loadProfiles(uid: String) async throws -> [PawlyPet] {
        let snapshot = try await db.collection("users").document(uid).getDocument()
        let ownedPets = decodeOwnedPets(snapshot.data()?["dogProfiles"] as? [[String: Any]] ?? [])
        var sharedPets: [PawlyPet] = []
        if Auth.auth().currentUser?.isEmailVerified == true {
            let accepted = try await db.collection("petInvitations").whereField("inviteeUid", isEqualTo: uid)
                .whereField("status", isEqualTo: "accepted").limit(to: 30).getDocuments()
            for invitation in accepted.documents {
                guard let sharedID = invitation.get("sharedPetId") as? String else { continue }
                let root = try await db.collection("sharedPets").document(sharedID).getDocument()
                guard root.exists, let owner = root.get("ownerUid") as? String,
                      let petID = root.get("petId") as? String else { continue }
                let profile = try await root.reference.collection("profile").document("current").getDocument()
                let name = profile.get("name") as? String ?? root.get("name") as? String ?? "Mascota compartida"
                sharedPets.append(PawlyPet(
                    id: petID,
                    name: name,
                    breed: "",
                    age: "",
                    description: "Perfil compartido",
                    photoURL: profile.get("photoUrl") as? String ?? "",
                    species: "Mascota",
                    ownerUID: owner
                ))
            }
        }
        var profiles = ownedPets
        // Older builds may already have created the owner's sharedPet root
        // without setting the isShared marker in dogProfiles. Detect that
        // state on sign-in and migrate private care data before new writes.
        for ownedPet in ownedPets where !ownedPet.isShared {
            let root = db.collection("sharedPets").document("\(uid)_\(ownedPet.id)")
            let rootSnapshot = try await root.getDocument()
            guard rootSnapshot.exists,
                  rootSnapshot.get("ownerUid") as? String == uid else { continue }
            let ownerMembership = try await root.collection("members").document(uid).getDocument()
            guard ownerMembership.exists else { continue }
            try await enableSharedCareSync(for: ownedPet)
            if let index = profiles.firstIndex(where: { $0.id == ownedPet.id }) { profiles[index].isShared = true }
        }

        return profiles + sharedPets
    }

    func loadSelection(uid: String) async -> PawlyPetSelection {
        let home = try? await db.collection("users").document(uid).collection("privateData").document("home")
            .getDocument()
        let selectedID = home?.get("selectedPetId") as? String
        let selectedName = home?.get("dogName") as? String
        return PawlyPetSelection(id: selectedID, name: selectedName)
    }

    func insert(_ pet: PawlyPet) async throws {
        let value = encode(pet)
        try await updateOwnedPetProfiles { current in
            current.filter { ($0["id"] as? String) != pet.id } + [value]
        }
    }

    func update(_ updated: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let clean = updated.name
        let photoURL = updated.photoURL
        if let owner = updated.ownerUID ?? (updated.isShared ? uid : nil) {
            let root = db.collection("sharedPets").document("\(owner)_\(updated.id)")
            let member = try await root.collection("members").document(uid).getDocument()
            guard member.get("role") as? String == "owner" || member.get("role") as? String == "editor" else {
                throw PawlyStoreError.noSharedAccess
            }
            let role = member.get("role") as? String ?? ""
            let profile = root.collection("profile").document("current")
            let batch = db.batch()
            if role == "owner" {
                batch.updateData(["name": clean, "updatedAt": FieldValue.serverTimestamp()], forDocument: root)
            }
            batch.setData([
                "petId": updated.id,
                "name": clean,
                "photoUrl": photoURL.isEmpty ? (NSNull() as Any) : (photoURL as Any),
                "updatedAt": FieldValue.serverTimestamp()
            ], forDocument: profile, merge: true)
            try await batch.commit()
            guard owner == uid else { return }
        }
        let fields = encode(updated)
        try await updateOwnedPetProfiles { current in
            var profiles = current
            guard let index = profiles.firstIndex(where: { ($0["id"] as? String) == updated.id }) else {
                throw PawlyStoreError.petNotFound
            }
            profiles[index].merge(fields) { _, new in new }
            return profiles
        }
    }

    private func encode(_ pet: PawlyPet) -> [String: Any] {
        [
            "id": pet.id,
            "name": pet.name,
            "breed": pet.breed,
            "age": pet.age,
            "description": pet.description,
            "photoUrl": pet.photoURL,
            "species": pet.species,
            "isShared": pet.isShared,
            "traits": [String]()
        ]
    }
    func delete(_ pet: PawlyPet) async throws {
        try await updateOwnedPetProfiles { current in current.filter { ($0["id"] as? String) != pet.id } }
    }
    func enableSharedCareSync(for pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let root = try sharedRoot(pet)
        try await migrateLegacyCollection(
            from: db.collection("users").document(uid).collection("petCare").document(pet.id).collection("passport"),
            to: root.collection("passport")
        )
        try await migrateLegacyCollection(
            from: db.collection("users").document(uid).collection("petCare").document(pet.id).collection("tasks"),
            to: root.collection("tasks")
        )
        try await updateOwnedPetProfiles { current in
            var updatedProfiles = current
            guard let index = updatedProfiles.firstIndex(where: { ($0["id"] as? String) == pet.id }) else {
                throw PawlyStoreError.petNotFound
            }
            updatedProfiles[index]["isShared"] = true
            return updatedProfiles
        }
    }
}
