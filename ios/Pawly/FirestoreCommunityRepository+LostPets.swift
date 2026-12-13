import Foundation
import CoreLocation
import Combine
import FirebaseAuth
import FirebaseFirestore

extension FirestoreCommunityRepository {
    func editLostPost(_ original: PawlyFeedPost, text: String, pin: PawlyLostPinEdit,
                      media: (image: String, video: String)?) async throws -> PawlyFeedPost
    {
        try requireVerified()
        guard let uid, original.authorId == uid,
              original.category == "LOST" else { throw PawlyCommunityError.invalidPost }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 2000 else { throw PawlyCommunityError.invalidPost }
        let textEdited = clean != original.text
        let post = db.collection("posts").document(original.id)
        let alert = db.collection("lostPetAlerts").document(original.id)
        let result = try await db.pawlyTransaction(DocumentSnapshot.self) { transaction, failure -> Any? in
            do {
                let current = try transaction.getDocument(post)
                guard current.exists, current.get("authorId") as? String == uid,
                      current.get("category") as? String == "LOST" else
                {
                    throw PawlyCommunityError.invalidPost
                }
                let currentText = current.get("text") as? String ?? ""
                if textEdited && currentText != original
                    .text && currentText != clean { throw PawlyLostEditError.changed }
                var fields: [String: Any] = [:]
                if textEdited { fields["text"] = clean }
                if textEdited || current.get("searchTokens") == nil {
                    fields["searchTokens"] = PawlyFeedFilter.tokens([textEdited ? clean : currentText,
                                                                     current.get("authorName") as? String ?? "",
                                                                     current.get("dogName") as? String ?? "", "LOST"])
                }
                if let media {
                    let oldImage = current.get("imageUrl") as? String ?? "",
                        oldVideo = current.get("videoUrl") as? String ?? ""
                    guard (oldImage == original.imageURL && oldVideo == original.videoURL) ||
                        (oldImage == media.image && oldVideo == media.video) else { throw PawlyLostEditError.changed }
                    fields["imageUrl"] = media.image
                    fields["videoUrl"] = media.video
                    let url = media.image.isEmpty ? media.video : media.image
                    fields["lostMediaAssetId"] = url.isEmpty ? FieldValue.delete() as Any : PawlyCloudinaryUploader
                        .indexID(for: url)
                }
                if pin != .keep {
                    let priorLat = current.get("lostLatCell") as? Int, priorLon = current.get("lostLonCell") as? Int
                    let invalidated = current.get("lostAreaEdited") as? Bool ?? false
                    let samePin = priorLat == original.lostLatCell && priorLon == original
                        .lostLonCell && invalidated == original.areaChanged
                    guard (samePin && PawlyLostNoticeText.area(in: currentText) == original.publishedArea) ||
                        (pin.matches(priorLat, priorLon, invalidated: invalidated) && PawlyLostNoticeText
                            .area(in: currentText) == PawlyLostNoticeText.area(in: clean))
                    else { throw PawlyLostEditError.changed }
                    let existing = try transaction.getDocument(alert)
                    let latitude: Any = pin.latitude.map { $0 as Any } ?? FieldValue.delete()
                    let longitude: Any = pin.longitude.map { $0 as Any } ?? FieldValue.delete()
                    fields["lostLatCell"] = latitude
                    fields["lostLonCell"] = longitude
                    fields["lostAreaEdited"] = pin == .clear
                    if existing.get("status") as? String == "active" {
                        var change: [String: Any] = ["latCell": latitude, "lonCell": longitude]
                        if pin == .clear { change["status"] = "paused" }
                        transaction.updateData(change, forDocument: alert)
                    }
                }
                if !fields.isEmpty { transaction.updateData(fields, forDocument: post) }
                return current
            } catch {
                failure?.pointee = error as NSError
                return nil
            }
        }
        guard let snapshot = result else { throw PawlyCommunityError.invalidPost }
        var updated = Self.feedPost(snapshot, uid: uid)
        if textEdited { updated.text = clean }
        if let media { updated.imageURL = media.image
            updated.videoURL = media.video
        }
        if pin != .keep {
            updated.areaChanged = pin == .clear
            updated.lostLatCell = pin.latitude
            updated.lostLonCell = pin.longitude
        }
        return updated
    }

    func loadLostPetSubscription() async throws -> PawlyLostPetSubscription? {
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        let document = try await db.collection("lostPetSubscriptions").document(uid).getDocument()
        guard document.exists,
              let latCell = document.get("latCell") as? NSNumber,
              let lonCell = document.get("lonCell") as? NSNumber else { return nil }
        return PawlyLostPetSubscription(
            updatedAt: (document.get("updatedAt") as? Timestamp)?.dateValue(),
            enabled: document.get("enabled") as? Bool ?? false,
            radiusKm: document.get("radiusKm") as? Int ?? 10,
            latitude: latCell.doubleValue / 100,
            longitude: lonCell.doubleValue / 100
        )
    }

    func disableLostPetSubscription() async throws {
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        try await db.collection("lostPetSubscriptions").document(uid).delete()
    }

    func saveLostPetSubscription(
        enabled: Bool,
        radiusKm: Int,
        latitude: Double,
        longitude: Double
    ) async throws {
        guard [5, 10, 20, 30, 50, 100].contains(radiusKm),
              (-90 ... 90).contains(latitude), (-180 ... 180).contains(longitude) else
        {
            throw PawlyLostPetError.invalidSubscription
        }
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        try await db.collection("lostPetSubscriptions").document(uid).setData([
            "uid": uid,
            "enabled": enabled,
            "radiusKm": radiusKm,
            "latCell": Int((latitude * 100).rounded()),
            "lonCell": Int((longitude * 100).rounded()),
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    func publishLostPetAlert(postID: String, dogName: String, coordinate: CLLocationCoordinate2D) async throws -> Int {
        try requireVerified()
        guard let uid else { throw PawlyCommunityError.notSignedIn }
        guard (-90 ... 90).contains(coordinate.latitude), (-180 ... 180).contains(coordinate.longitude),
              !postID.isEmpty, postID.count <= 128 else
        {
            throw PawlyLostPetError.invalidLocation
        }
        try await db.collection("lostPetAlerts").document(postID).setData([
            "postId": postID,
            "authorUid": uid,
            "dogName": String(dogName.prefix(40)),
            "latCell": Int((coordinate.latitude * 100).rounded()),
            "lonCell": Int((coordinate.longitude * 100).rounded()),
            "status": "active",
            "createdAt": FieldValue.serverTimestamp()
        ])
        return try await PawlyBackendClient.dispatchLostPetAlert(alertID: postID)
    }
}
