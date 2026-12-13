import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyCareRepository {
    func careLogsRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("careLogs")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("careLogs")
    }

    func loadCareLogs(_ pet: PawlyPet, limit: Int = 100) async throws -> [PawlyCareLogEntry] {
        try await carePage(pet, limit: limit).rows
    }

    // Both histories use the same (timestamp, document ID) order. Resume after
    // the last item consumed from the merged page, including ties across roots.
    func carePage(_ pet: PawlyPet, after: PawlyCareCursor? = nil, limit: Int = 30) async throws
        -> (rows: [PawlyCareLogEntry], next: PawlyCareCursor?)
    {
        guard (1 ... 500).contains(limit) else { throw PawlyStoreError.invalidTask }
        try await ensureSharedPet(pet)
        var sources = [try careLogsRoot(pet)]
        if pet.isShared && pet.ownerUID == nil, let uid {
            sources.append(db.collection("users").document(uid).collection("petCare")
                .document(pet.id).collection("careLogs"))
        }
        var seen = Set<String>()
        var items = [(QueryDocumentSnapshot, Timestamp)]()
        for source in sources {
            var query = source.order(by: "occurredAt", descending: true)
                .order(by: FieldPath.documentID(), descending: true)
            if let after { query = query.start(after: [after.timestamp, after.id]) }
            let result = try await query.limit(to: limit + 1).getDocuments()
            try Task.checkCancellation()
            for doc in result.documents {
                guard let stamp = doc.get("occurredAt") as? Timestamp,
                      seen.insert(doc.documentID).inserted else { continue }
                items.append((doc, stamp))
            }
        }
        items.sort { a, b in
            if a.1.seconds != b.1.seconds { return a.1.seconds > b.1.seconds }
            if a.1.nanoseconds != b.1.nanoseconds { return a.1.nanoseconds > b.1.nanoseconds }
            return b.0.documentID.utf8.lexicographicallyPrecedes(a.0.documentID.utf8)
        }
        let page = items.prefix(limit)
        let next = items.count > limit ? page.last
            .map { PawlyCareCursor(timestamp: $0.1, id: $0.0.documentID) } : nil
        return (page.compactMap { Self.careEntry($0.0) }, next)
    }

    private static func careEntry(_ document: QueryDocumentSnapshot) -> PawlyCareLogEntry? {
        guard let title = document.get("taskTitle") as? String else { return nil }
        return PawlyCareLogEntry(
            id: document.documentID,
            taskTitle: title,
            action: document.get("action") as? String ?? "Otro",
            actorUID: document.get("actorUid") as? String ?? "",
            actorName: document.get("actorName") as? String ?? "Cuidador",
            occurredAt: (document.get("occurredAt") as? Timestamp)?.dateValue(),
            note: document.get("note") as? String ?? "",
            distanceKm: (document.get("distanceKm") as? NSNumber)?.doubleValue,
            mapURL: document.get("mapUrl") as? String ?? "",
            description: document.get("description") as? String ?? "",
            walker: document.get("walker") as? String ?? "",
            photoURLs: document.get("photoUrls") as? [String] ?? [], videoURL: document.get("videoUrl") as? String ?? ""
        )
    }

    func dailyCareChanges(_ pet: PawlyPet,
                          interval: DateInterval) async throws -> AsyncThrowingStream<[PawlyCareLogEntry], Error>
    {
        try await ensureSharedPet(pet)
        var sources = [try careLogsRoot(pet)]
        if pet.isShared && pet.ownerUID == nil, let uid {
            sources
                .append(db.collection("users").document(uid).collection("petCare").document(pet.id)
                    .collection("careLogs"))
        }
        return AsyncThrowingStream { stream in
            var latest = [Int: [PawlyCareLogEntry]]()
            let listeners = sources.enumerated().map { index, source in
                source.whereField("occurredAt", isGreaterThanOrEqualTo: Timestamp(date: interval.start))
                    .whereField("occurredAt", isLessThan: Timestamp(date: interval.end))
                    .addSnapshotListener { snap, error in
                        if let error { stream.finish(throwing: error)
                            return
                        }
                        guard let snap else { return }
                        latest[index] = snap.documents.compactMap(Self.careEntry)
                        var seen = Set<String>()
                        let entries = latest.keys.sorted().flatMap { latest[$0] ?? [] }
                            .filter { seen.insert($0.id).inserted }
                        stream
                            .yield(entries.sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) })
                    }
            }
            let cleanup = PawlySubscriptions(listeners)
            stream.onTermination = { _ in Task { @MainActor in
                cleanup.stop()
            } }
        }
    }

    func logCareAction(
        pet: PawlyPet,
        taskTitle: String,
        action: String,
        note: String = "",
        distanceKm: Double? = nil,
        description: String = "",
        walker: String = "",
        photoURLs: [String] = [],
        mapURL: String = "", videoURL: String = ""
    ) async throws -> PawlyCareLogEntry {
        try await ensureSharedPet(pet)
        guard let user = Auth.auth().currentUser else { throw PawlyStoreError.notSignedIn }
        let allowedActions = ["Paseo", "Comida", "Medicación", "Higiene", "Otro"]
        let cleanTitle = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanWalker = walker.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            !cleanTitle.isEmpty, cleanTitle.count <= 120,
            allowedActions.contains(action),
            cleanNote.count <= 500,
            cleanDescription.count <= 600,
            cleanWalker.count <= 80,
            distanceKm == nil || (distanceKm!.isFinite && distanceKm! >= 0.01 && distanceKm! <= 1000),
            photoURLs.count <= 4,
            photoURLs.allSatisfy({ $0.hasPrefix("https://") && $0.count <= 2048 }),
            mapURL.count <= 2048,
            mapURL.isEmpty || (URL(string: mapURL)?.scheme?.lowercased() == "https")
        else { throw PawlyStoreError.invalidTask }

        let actorProfile = try await db.collection("users").document(user.uid).getDocument()
        let actorName = (actorProfile.get("displayName") as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (actorProfile.get("username") as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Cuidador"
        let reference = try careLogsRoot(pet).document()
        var data: [String: Any] = [
            "id": reference.documentID,
            "taskTitle": cleanTitle,
            "action": action,
            "actorUid": user.uid,
            "actorName": String(actorName.prefix(80)),
            "occurredAt": FieldValue.serverTimestamp(),
            "note": cleanNote,
            "description": cleanDescription,
            "walker": cleanWalker,
            "photoUrls": photoURLs,
            "mapUrl": mapURL
        ]
        if !videoURL.isEmpty { data["videoUrl"] = videoURL
            data["videoAssetId"] = PawlyCloudinaryUploader.indexID(for: videoURL)
        }
        if let distanceKm { data["distanceKm"] = distanceKm }
        try await reference.setData(data)
        return PawlyCareLogEntry(id: reference.documentID, taskTitle: cleanTitle, action: action, actorUID: user.uid,
                                 actorName: String(actorName.prefix(80)), occurredAt: Date(), note: cleanNote,
                                 distanceKm: distanceKm, mapURL: mapURL,
                                 description: cleanDescription, walker: cleanWalker, photoURLs: photoURLs,
                                 videoURL: videoURL)
    }

    func deleteCareLog(_ id: String, pet: PawlyPet) async throws {
        try await careLogsRoot(pet).document(id).delete()
    }
}
