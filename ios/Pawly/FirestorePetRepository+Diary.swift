import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyDiaryRepository {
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
                let counts = try await (all, dated)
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
    func addDiaryEntry(_ text: String, pet: PawlyPet, draftID: UUID) async throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 12000 else { throw PawlyStoreError.invalidDiary }
        try await ensureSharedPet(pet)
        let root = try sharedRoot(pet)
        let collection = root.collection("diary")
        try Task.checkCancellation()
        let last = try await collection.order(by: "position", descending: true).limit(to: 1)
            .getDocuments(source: .server)
        try Task.checkCancellation()
        // A previous attempt can commit after the UI timeout. Never allocate a second entry for it.
        let ref = collection.document("entry_\(draftID.uuidString)")
        let latest = last.documents.first
        let retry = latest?.documentID == ref.documentID
        if retry, latest?.metadata.hasPendingWrites == false, latest?.get("text") as? String == clean { return }
        let next = (latest?.get("position") as? Int ?? -1) + (retry ? 0 : 1)
        guard (0 ..< 500).contains(next) else { throw PawlyStoreError.diaryLimit }
        try await ref.setData([
            "id": ref.documentID,
            "text": clean,
            "position": next,
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    func deleteDiaryEntry(_ id: String, pet: PawlyPet) async throws {
        try await ensureSharedPet(pet)
        try await sharedRoot(pet).collection("diary").document(id).delete()
    }
}
