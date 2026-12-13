import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyPassportRepository {
    private func passportRoot(_ pet: PawlyPet) throws -> CollectionReference {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        if let owner = pet.ownerUID ?? (pet.isShared ? uid : nil) {
            return db.collection("sharedPets").document("\(owner)_\(pet.id)").collection("passport")
        }
        return db.collection("users").document(uid).collection("petCare").document(pet.id).collection("passport")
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
}
