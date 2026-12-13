import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyRoutineRepository {
    private func tasksRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("tasks")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("tasks")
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
}
