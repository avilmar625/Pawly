import Foundation
import Combine
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class PawlyPetStore: ObservableObject {
    @Published private(set) var pets: [PawlyPet] = []
    @Published var selectedPetID: String? {
        didSet {
            if let uid { UserDefaults.standard.set(selectedPetID, forKey: Self.selectionKey(uid)) }
        }
    }
    @Published var isLoading = false
    @Published var errorMessage: String?
    let db = Firestore.firestore()
    var uid: String? { Auth.auth().currentUser?.uid }
    private var petListener: ListenerRegistration?
    private var homeListener: ListenerRegistration?
    private var invitationListener: ListenerRegistration?
    private var sharedProfileListeners: [String: ListenerRegistration] = [:]
    private var isListening = false
    private var applyingRemoteSelection = false
    var selectedPet: PawlyPet? { pets.first(where: { $0.id == selectedPetID }) ?? pets.first }

    private static func selectionKey(_ uid: String) -> String { "pawly.selectedPetID." + uid }

    init() {
        if let uid = Auth.auth().currentUser?.uid {
            selectedPetID = UserDefaults.standard.string(forKey: Self.selectionKey(uid))
        }
    }

    deinit {
        petListener?.remove()
        homeListener?.remove()
        invitationListener?.remove()
        sharedProfileListeners.values.forEach { $0.remove() }
    }

    func startListening() {
        guard let uid else { return }
        isListening = true

        petListener?.remove()
        petListener = db.collection("users").document(uid).addSnapshotListener { [weak self] snapshot, error in
            guard let self, let snapshot, error == nil else { return }
            Task { @MainActor in
                let currentShared = self.pets.filter { $0.ownerUID != nil }
                let owned = self.decodeOwnedPets(snapshot.data()?["dogProfiles"] as? [[String: Any]] ?? [])
                self.pets = owned + currentShared
                self.syncSharedProfileListeners(uid: uid)
            }
        }

        homeListener?.remove()
        homeListener = db.collection("users").document(uid)
            .collection("privateData").document("home")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let snapshot, error == nil else { return }
                Task { @MainActor in
                    self.applyRemoteSelection(snapshot: snapshot)
                }
            }

        invitationListener?.remove()
        if Auth.auth().currentUser?.isEmailVerified == true {
            invitationListener = db.collection("petInvitations")
                .whereField("inviteeUid", isEqualTo: uid)
                .whereField("status", isEqualTo: "accepted")
                .addSnapshotListener { [weak self] _, error in
                    guard let self, error == nil else { return }
                    Task { @MainActor in
                        await self.loadPets()
                        self.syncSharedProfileListeners(uid: uid)
                    }
                }
        }
        syncSharedProfileListeners(uid: uid)
    }

    private func applyRemoteSelection(snapshot: DocumentSnapshot?) {
        guard !applyingRemoteSelection, let snapshot, snapshot.exists else { return }
        let selectedID = snapshot.get("selectedPetId") as? String
        let selectedName = snapshot.get("dogName") as? String
        let matching = selectedID.flatMap { id in pets.first(where: { $0.id == id }) }
            ?? selectedName.flatMap { name in pets.first(where: { $0.name == name }) }
        if let matching {
            applyingRemoteSelection = true
            selectedPetID = matching.id
            applyingRemoteSelection = false
        } else if !pets.contains(where: { $0.id == selectedPetID }) {
            selectedPetID = pets.first?.id
        }
    }

    private func syncSharedProfileListeners(uid: String) {
        guard isListening else { return }
        let sharedPets = pets.filter { $0.ownerUID != nil || $0.isShared }
        let desiredKeys = Set(sharedPets.map { "\($0.ownerUID ?? uid)_\($0.id)" })

        for key in Array(sharedProfileListeners.keys) where !desiredKeys.contains(key) {
            sharedProfileListeners[key]?.remove()
            sharedProfileListeners[key] = nil
        }

        for pet in sharedPets {
            let ownerUID = pet.ownerUID ?? uid
            let key = "\(ownerUID)_\(pet.id)"
            guard sharedProfileListeners[key] == nil else { continue }
            sharedProfileListeners[key] = db.collection("sharedPets").document(key)
                .collection("profile").document("current")
                .addSnapshotListener { [weak self] snapshot, error in
                    guard let self, let snapshot, error == nil, snapshot.exists else { return }
                    Task { @MainActor in
                        guard let index = self.pets.firstIndex(where: {
                            $0.id == pet.id && $0.ownerUID == pet.ownerUID
                        }) else { return }
                        let current = self.pets[index]
                        self.pets[index] = PawlyPet(
                            id: current.id,
                            name: snapshot.get("name") as? String ?? current.name,
                            breed: current.breed,
                            age: current.age,
                            description: current.description,
                            photoURL: snapshot.get("photoUrl") as? String ?? current.photoURL,
                            species: current.species,
                            ownerUID: current.ownerUID,
                            isShared: current.isShared
                        )
                    }
                }
        }
    }

    func stopListening() {
        isListening = false
        petListener?.remove()
        petListener = nil
        homeListener?.remove()
        homeListener = nil
        invitationListener?.remove()
        invitationListener = nil
        sharedProfileListeners.values.forEach { $0.remove() }
        sharedProfileListeners.removeAll()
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

    private func persistSelectedPet(_ pet: PawlyPet) {
        guard let uid, !applyingRemoteSelection else { return }
        selectedPetID = pet.id
        let names = pets.map { $0.name }
        db.collection("users").document(uid).collection("privateData").document("home").setData([
            "dogName": pet.name,
            "dogProfiles": names,
            "selectedPetId": pet.id,
            "updatedAt": FieldValue.serverTimestamp()
        ], merge: true) { [weak self] error in
            if let error { Task { @MainActor in
                self?.errorMessage = "No se pudo sincronizar la mascota seleccionada: \(error.localizedDescription)"
            } }
        }
    }

    func loadPets() async {
        guard let uid else { return }
        isLoading = true
        defer { isLoading = false }
        do {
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
            pets = ownedPets + sharedPets
            if isListening {
                syncSharedProfileListeners(uid: uid)
            }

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
            }

            let home = try? await db.collection("users").document(uid).collection("privateData").document("home")
                .getDocument()
            let selectedID = home?.get("selectedPetId") as? String
            let selectedName = home?.get("dogName") as? String
            let remoteSelection = selectedID.flatMap { id in pets.first(where: { $0.id == id }) }
                ?? selectedName.flatMap { name in pets.first(where: { $0.name == name }) }
            if let remoteSelection {
                applyingRemoteSelection = true
                selectedPetID = remoteSelection.id
                applyingRemoteSelection = false
            } else if !pets.contains(where: { $0.id == selectedPetID }) {
                selectedPetID = pets.first?.id
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    func select(_ pet: PawlyPet) { persistSelectedPet(pet) }

    func savePet(
        name: String,
        breed: String,
        age: String,
        species: String,
        description: String,
        photoURL: String = ""
    ) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { throw PawlyStoreError.invalidPetName }
        let pet = PawlyPet(
            id: UUID().uuidString,
            name: clean,
            breed: breed.trimmingCharacters(in: .whitespacesAndNewlines),
            age: age.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            photoURL: photoURL,
            species: species
        )
        try await updateOwnedPetProfiles { current in
            current.filter { ($0["id"] as? String) != pet.id } + [self.encode(pet)]
        }
        let updatedOwned = pets.filter { $0.ownerUID == nil && $0.id != pet.id } + [pet]
        pets = updatedOwned + pets.filter { $0.ownerUID != nil }
        persistSelectedPet(pet)
    }
    func updatePet(
        _ original: PawlyPet,
        name: String,
        breed: String,
        age: String,
        species: String,
        description: String,
        photoURL: String
    ) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { throw PawlyStoreError.invalidPetName }
        let updated = PawlyPet(id: original.id, name: clean,
                               breed: breed.trimmingCharacters(in: .whitespacesAndNewlines),
                               age: age.trimmingCharacters(in: .whitespacesAndNewlines),
                               description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                               photoURL: photoURL, species: species, ownerUID: original.ownerUID,
                               isShared: original.isShared)
        if let owner = original.ownerUID ?? (original.isShared ? uid : nil) {
            let root = db.collection("sharedPets").document("\(owner)_\(original.id)")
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
            if owner == uid {
                try await updateOwnedPetProfiles { current in
                    var updatedProfiles = current
                    guard let index = updatedProfiles.firstIndex(where: { ($0["id"] as? String) == original.id }) else {
                        throw PawlyStoreError.petNotFound
                    }
                    var value = updatedProfiles[index]
                    value.merge(self.encode(updated)) { _, new in new }
                    updatedProfiles[index] = value
                    return updatedProfiles
                }
            }
            pets = pets
                .map {
                    $0.id == original
                        .id && ($0.ownerUID == owner || ($0.ownerUID == nil && owner == uid)) ? updated : $0
                }
        } else {
            try await updateOwnedPetProfiles { current in
                var updatedProfiles = current
                guard let index = updatedProfiles.firstIndex(where: { ($0["id"] as? String) == original.id }) else {
                    throw PawlyStoreError.petNotFound
                }
                var value = updatedProfiles[index]
                value.merge(self.encode(updated)) { _, new in new }
                updatedProfiles[index] = value
                return updatedProfiles
            }
            let owned = pets.filter { $0.ownerUID == nil }.map { $0.id == original.id ? updated : $0 }
            pets = owned + pets.filter { $0.ownerUID != nil }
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
    func deletePet(_ pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard pet.ownerUID == nil else { throw PawlyStoreError.noSharedAccess }
        guard !pet.isShared else { throw PawlyStoreError.sharedPetCannotDelete }
        try await updateOwnedPetProfiles { current in current.filter { ($0["id"] as? String) != pet.id } }
        let updatedOwned = pets.filter { $0.ownerUID == nil && $0.id != pet.id }
        pets = updatedOwned + pets.filter { $0.ownerUID != nil }
        if selectedPetID == pet.id, let next = pets.first { persistSelectedPet(next) }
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
        pets = pets.map { value in
            guard value.id == pet.id && value.ownerUID == nil else { return value }
            return PawlyPet(
                id: value.id, name: value.name, breed: value.breed, age: value.age,
                description: value.description, photoURL: value.photoURL,
                species: value.species, ownerUID: nil, isShared: true
            )
        }
    }
}
