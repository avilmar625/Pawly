import Foundation
import FirebaseAuth
import FirebaseFirestore

typealias PawlyAgendaUpdate = @MainActor (Result<[PawlyLocalReminder], Error>) -> Void

@MainActor protocol PawlyReminderRepository {
    var uid: String? { get }
    var verified: Bool { get }
    func observe(path: String, petName: String, receive: @escaping PawlyAgendaUpdate) -> PawlyObservation
    func save(_ item: PawlyLocalReminder, path: String, uid: String) async throws
    func remove(path: String, id: String) async throws
}

@MainActor final class FirestoreReminderRepository: PawlyReminderRepository {
    private let db = Firestore.firestore()
    var uid: String? { Auth.auth().currentUser?.uid }
    var verified: Bool { Auth.auth().currentUser?.isEmailVerified == true }

    func observe(path: String, petName: String, receive: @escaping PawlyAgendaUpdate) -> PawlyObservation {
        let registration = db.collection(path).order(by: "date")
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                Task { @MainActor in
                    if let error { receive(.failure(error))
                        return
                    }
                    guard let snapshot, !snapshot.metadata.isFromCache,
                          !snapshot.metadata.hasPendingWrites else { return }
                    let remote = snapshot.documents.compactMap { document -> PawlyLocalReminder? in
                        guard let title = document.get("title") as? String,
                              let millis = document.get("date") as? NSNumber else { return nil }
                        return PawlyLocalReminder(id: document.documentID, title: title, petName: petName,
                                                  date: Date(timeIntervalSince1970: millis.doubleValue / 1000),
                                                  category: document.get("category") as? String ?? "Personal")
                    }
                    receive(.success(remote))
                }
            }
        return PawlyObservation { registration.remove() }
    }

    func save(_ item: PawlyLocalReminder, path: String, uid: String) async throws {
        let ref = db.collection(path).document(item.id)
        let saved = item
        let id = item.id
        _ = try await db.pawlyTransaction(Void.self) { transaction, failure -> Any? in
            let mutable: [String: Any] = [
                "title": saved.title,
                "date": Int64(saved.date.timeIntervalSince1970 * 1000),
                "category": saved.category,
                "updatedAt": FieldValue.serverTimestamp()
            ]
            do {
                if try transaction.getDocument(ref).exists { transaction.updateData(mutable, forDocument: ref) }
                else { transaction.setData(
                    mutable.merging(["id": id, "createdBy": uid]) { original, _ in original },
                    forDocument: ref
                ) }
            } catch {
                failure?.pointee = error as NSError
            }
            return nil
        }
    }

    func remove(path: String, id: String) async throws {
        try await db.collection(path).document(id).delete()
    }
}
