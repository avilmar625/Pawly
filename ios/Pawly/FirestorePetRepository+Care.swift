import Foundation
import Combine
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyCareRepository {
    private func passportRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("passport")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("passport")
    }
    private func tasksRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("tasks")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("tasks")
    }
    private func careLogsRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("careLogs")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("careLogs")
    }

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

    func loadPassport(_ pet: PawlyPet) async throws -> [PawlyPassportEntry] {
        try await ensureSharedPet(pet)
        let snapshot = try await passportRoot(pet).getDocuments()
        return snapshot.documents.compactMap { d in
            guard let title = d.get("title") as? String else { return nil }
            return PawlyPassportEntry(
                id: d.documentID,
                type: d.get("type") as? String ?? "Otro",
                title: title,
                detail: d.get("detail") as? String ?? "",
                date: d.get("date") as? String ?? "",
                product: d.get("product") as? String ?? "",
                dose: d.get("dose") as? String ?? "",
                frequency: d.get("frequency") as? String ?? "",
                clinic: d.get("clinic") as? String ?? "",
                nextDoseDate: d.get("nextDoseDate") as? String ?? "",
                status: d.get("status") as? String ?? "REALIZADO",
                reminderEnabled: d.get("reminderEnabled") as? Bool ?? false,
                reminderTime: d.get("reminderTime") as? String ?? "09:00",
                createdAtOrder: d.get("createdAtOrder") as? Int ?? 0
            )
        }.sorted {
            if $0.date == $1.date { return $0.createdAtOrder > $1.createdAtOrder }
            return $0.date > $1.date
        }
    }
    func savePassport(_ e: PawlyPassportEntry, pet: PawlyPet) async throws {
        try await ensureSharedPet(pet)
        guard !e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              e.title.count <= 120, e.detail.count <= 1200, e.type.count <= 40, e.date.count <= 40,
              e.product.count <= 120, e.dose.count <= 120, e.frequency.count <= 120, e.clinic.count <= 120,
              e.nextDoseDate.isEmpty || e.nextDoseDate
                  .range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil,
              ["PENDIENTE", "REALIZADO", "VENCIDO"].contains(e.status),
              e.reminderTime.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil
        else { throw PawlyStoreError.invalidEntry }
        let ref = try passportRoot(pet).document(e.id)
        let existing = try await ref.getDocument()
        let order = existing.get("createdAtOrder") as? Int ?? Int(Date().timeIntervalSince1970 * 1_000)
        try await ref.setData([
            "id": e.id, "type": e.type, "title": e.title, "detail": e.detail, "date": e.date,
            "product": e.product, "dose": e.dose, "frequency": e.frequency, "clinic": e.clinic,
            "nextDoseDate": e.nextDoseDate, "status": e.status,
            "reminderEnabled": e.reminderEnabled, "reminderTime": e.reminderTime,
            "createdAtOrder": order
        ])
    }
    func deletePassport(_ id: String, pet: PawlyPet) async throws { try await ensureSharedPet(pet)
        try await passportRoot(pet).document(id).delete()
    }

    func loadTasks(_ pet: PawlyPet) async throws -> [PawlyCareTask] {
        try await ensureSharedPet(pet)
        let snapshot = try await tasksRoot(pet).getDocuments()
        return Self.decodeTasks(snapshot.documents)
    }

    func taskChanges(_ pet: PawlyPet) async throws -> AsyncThrowingStream<[PawlyCareTask], Error> {
        try await ensureSharedPet(pet)
        let root = try tasksRoot(pet)
        return AsyncThrowingStream { stream in
            let listener = root.addSnapshotListener { snap, error in
                if let error { stream.finish(throwing: error) }
                else if let snap { stream.yield(Self.decodeTasks(snap.documents)) }
            }
            let cleanup = PawlySubscriptions([listener])
            stream.onTermination = { _ in Task { @MainActor in
                cleanup.stop()
            } }
        }
    }

    private static func decodeTasks(_ documents: [QueryDocumentSnapshot]) -> [PawlyCareTask] {
        return documents.compactMap { d in
            guard let title = d.get("title") as? String else { return nil }
            return PawlyCareTask(
                id: d.documentID,
                title: title,
                responsible: d.get("responsible") as? String ?? "",
                frequency: d.get("frequency") as? String ?? "",
                completed: d.get("completed") as? Bool ?? false,
                dose: d.get("dose") as? String ?? "",
                time: d.get("time") as? String ?? "",
                completedOn: d.get("completedOn") as? String ?? "",
                action: d.get("action") as? String ?? "Otro",
                daysOfWeek: d.get("daysOfWeek") as? [Int], startDay: d.get("startDay") as? String ?? ""
            )
        }
    }
    func saveTasks(_ tasks: [PawlyCareTask], pet: PawlyPet) async throws {
        try await ensureSharedPet(pet)
        let batch = db.batch()
        let root = try tasksRoot(pet)
        for t in tasks {
            let allowedActions = ["Paseo", "Comida", "Medicación", "Higiene", "Otro"]
            guard !t.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  t.title.count <= 120,
                  t.responsible.count <= 80,
                  t.frequency.count <= 80,
                  t.dose.count <= 80,
                  t.time.count <= 5,
                  t.completedOn.count <= 10,
                  allowedActions.contains(t.action),
                  t
                      .daysOfWeek == nil ||
                      (t.frequency == "Semanal" && (t.daysOfWeek?.count ?? 0) <= 7 && Set(t.daysOfWeek ?? [])
                          .isSubset(of: Set(1 ... 7)))
            else { throw PawlyStoreError.invalidTask }

            var data: [String: Any] = [
                "id": t.id,
                "title": t.title,
                "responsible": t.responsible,
                "frequency": t.frequency,
                "completed": t.completed,
                "dose": t.dose,
                "time": t.time,
                "completedOn": t.completedOn,
                "action": t.action
            ]
            if let days = t.daysOfWeek { data["daysOfWeek"] = days }
            data["startDay"] = t.startDay
            batch.setData(data, forDocument: root.document(t.id))
        }
        try await batch.commit()
    }
    func routineChecks(pet: PawlyPet, taskIDs: [String],
                       day: String) throws -> AsyncThrowingStream<Set<String>, Error>
    {
        let root = try careLogsRoot(pet)
        let ids = taskIDs.map { "routine_" + $0 + "_" + day }
        return AsyncThrowingStream { stream in
            var groups = [Int: Set<String>]()
            let starts = Array(stride(from: 0, to: ids.count, by: 10))
            if starts.isEmpty { stream.yield([])
                stream.finish()
                return
            }
            let subscriptions = starts.map { start in
                root.whereField(FieldPath.documentID(), in: Array(ids[start ..< min(start + 10, ids.count)]))
                    .addSnapshotListener { snap, error in
                        if let error { stream.finish(throwing: error)
                            return
                        }
                        guard let snap else { return }
                        groups[start] = Set(snap.documents.map(\.documentID))
                        if groups.count == starts.count { stream.yield(Set(groups.values.flatMap { $0 })) }
                    }
            }
            let cleanup = PawlySubscriptions(subscriptions)
            stream.onTermination = { _ in Task { @MainActor in
                cleanup.stop()
            } }
        }
    }

    func setRoutine(_ task: PawlyCareTask, completed: Bool, day: String, pet: PawlyPet) async throws {
        try await ensureSharedPet(pet)
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let taskRef = try tasksRoot(pet).document(task.id)
        let log = try careLogsRoot(pet).document("routine_" + task.id + "_" + day)
        let profile = try await db.collection("users").document(uid).getDocument()
        let actor = profile.get("displayName") as? String ?? "Pawly"
        _ = try await db.pawlyTransaction(Void.self) { transaction, failure in
            do {
                let current = try transaction.getDocument(taskRef)
                let record = try transaction.getDocument(log)
                guard let title = current.get("title") as? String else { throw PawlyStoreError.invalidTask }
                if completed && !record.exists {
                    transaction.setData(
                        ["id": log.documentID, "taskTitle": title, "action": current.get("action") as? String ?? "Otro",
                         "actorUid": uid, "actorName": String(actor.prefix(80)), "note": "",
                         "occurredAt": FieldValue.serverTimestamp()],
                        forDocument: log
                    )
                } else if !completed && record.exists { transaction.deleteDocument(log) }
                let latest = current.get("completedOn") as? String ?? ""
                if latest <= day || current.get("completed") as? Bool != true {
                    transaction.updateData(
                        ["completed": completed, "completedOn": completed ? day : ""],
                        forDocument: taskRef
                    )
                }
            } catch {
                failure?.pointee = error as NSError
            }
            return nil
        }
    }

    func deleteTask(_ id: String, pet: PawlyPet) async throws { try await ensureSharedPet(pet)
        try await tasksRoot(pet).document(id).delete()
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
        let existing = try await root.getDocument()
        if !existing.exists {
            let profile = try await db.collection("users").document(uid).getDocument()
            let name = profile.get("displayName") as? String ?? profile.get("username") as? String ?? "Propietario"
            let username = profile.get("username") as? String ?? ""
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
            try await batch.commit()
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

    func loadDiary(_ pet: PawlyPet) async throws -> [PawlyDiaryEntry] {
        try await diaryPage(pet, limit: 500).rows.sorted {
            ($0.date ?? $0.updatedAt ?? .distantPast) > ($1.date ?? $1.updatedAt ?? .distantPast)
        }
    }

    func diaryPage(_ pet: PawlyPet, after: PawlyDiaryCursor? = nil, limit: Int = 30) async throws
        -> (rows: [PawlyDiaryEntry], next: PawlyDiaryCursor?)
    {
        guard (1 ... 500).contains(limit) else { throw PawlyStoreError.invalidDiary }
        try await ensureSharedPet(pet)
        let collection = try sharedRoot(pet).collection("diary")
        var field = after?.sortField ?? "position"
        if after == nil, limit < 500 {
            // Android writes position zero. Prefer the common server timestamp, but keep
            // older entries without that field reachable and retain the same order per cursor.
            do {
                async let all = collection.count.getAggregation(source: .server)
                async let dated = collection.whereField(
                    "updatedAt",
                    isGreaterThanOrEqualTo: Timestamp(seconds: 0, nanoseconds: 0)
                )
                .count.getAggregation(source: .server)
                let counts = try await(all, dated)
                if counts.0.count == counts.1.count { field = "updatedAt" }
            } catch {
                try Task.checkCancellation()
                // Offline cache and legacy stores support ordering by position.
            }
        }
        var query = collection.order(by: field, descending: true)
        if let after { query = query.start(afterDocument: after.document) }
        let snapshot = try await query.limit(to: limit + 1).getDocuments()
        let page = snapshot.documents.prefix(limit)
        let rows = page.compactMap { d -> PawlyDiaryEntry? in
            guard let text = d.get("text") as? String else { return nil }
            let payload = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
            let timestamp = (d.get("updatedAt") as? Timestamp)?.dateValue()
            let date = (payload?["date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
            return PawlyDiaryEntry(id: d.documentID, text: payload?["text"] as? String ?? text,
                                   title: payload?["title"] as? String ?? text,
                                   category: payload?["category"] as? String ?? "Otros",
                                   photos: payload?["photos"] as? [String] ?? [], date: date,
                                   position: d.get("position") as? Int ?? 0, updatedAt: timestamp,
                                   mediaOrder: payload?["mediaOrder"] as? [Int] ?? [],
                                   videoURLs: payload?["videoUrls"] as? [String] ?? [payload?["videoUrl"] as? String]
                                       .compactMap { $0 }.filter { !$0.isEmpty })
        }
        let next = snapshot.documents.count > limit ? page.last
            .map { PawlyDiaryCursor(document: $0, sortField: field) } : nil
        return (rows, next)
    }
    func addDiaryEntry(_ text: String, pet: PawlyPet) async throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 12000 else { throw PawlyStoreError.invalidDiary }
        try await ensureSharedPet(pet)
        let root = try sharedRoot(pet)
        let collection = root.collection("diary")
        let last = try await collection.order(by: "position", descending: true).limit(to: 1).getDocuments()
        let next = (last.documents.first?.get("position") as? Int ?? -1) + 1
        guard next < 500 else { throw PawlyStoreError.diaryLimit }
        let ref = collection.document("entry_\(UUID().uuidString)")
        try await ref.setData([
            "id": ref.documentID,
            "text": clean,
            "position": next,
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }
    func galleryPage(_ pet: PawlyPet, newest: Bool,
                     after cursor: PawlyGalleryCursor?) async throws -> PawlyGalleryPage
    {
        var query = try galleryRoot(pet).order(by: "createdAt", descending: newest).limit(to: 60)
        if let cursor { query = query.start(afterDocument: cursor.document) }
        let page = try await query.getDocuments()
        let entries = page.documents.compactMap { doc -> (PawlyMediaItem, Date)? in
            guard let raw = doc.get("url") as? String, let url = URL(string: raw),
                  url.scheme == "https" else { return nil }
            let media: PawlyMediaItem = doc.get("kind") as? String == "video" ? .video(url) : .photo(url)
            return (media, (doc.get("createdAt") as? Timestamp)?.dateValue() ?? .distantPast)
        }
        let next = page.documents.count == 60 ? page.documents.last.map { PawlyGalleryCursor(document: $0) } : nil
        return PawlyGalleryPage(entries: entries, next: next)
    }

    private func galleryRoot(_ pet: PawlyPet) throws -> CollectionReference {
        try sharedRoot(pet).collection("gallery")
    }

    func addGalleryMedia(_ pet: PawlyPet, image: String, video: String) async throws {
        try await ensureSharedPet(pet)
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let root = try galleryRoot(pet)
        let batch = db.batch()
        for (kind, url) in [("image", image), ("video", video)] where !url.isEmpty {
            let id = PawlyCloudinaryUploader.indexID(for: url)
            let ref = root.document(id)
            if try await ref.getDocument().exists { continue }
            batch.setData(
                ["kind": kind, "url": url, "owner": uid, "createdAt": FieldValue.serverTimestamp()],
                forDocument: ref
            )
        }
        try await batch.commit()
    }

    func deleteDiaryEntry(_ id: String, pet: PawlyPet) async throws {
        try await ensureSharedPet(pet)
        try await sharedRoot(pet).collection("diary").document(id).delete()
    }
}

@MainActor final class PawlySubscriptions {
    private let listeners: [ListenerRegistration]
    init(_ listeners: [ListenerRegistration]) { self.listeners = listeners }
    func stop() { listeners.forEach { $0.remove() } }
}
