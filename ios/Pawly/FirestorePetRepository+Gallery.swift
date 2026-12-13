import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirestorePetRepository: PawlyGalleryRepository {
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
}
