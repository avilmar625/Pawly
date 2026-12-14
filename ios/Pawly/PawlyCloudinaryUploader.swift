import Foundation
import CryptoKit
import FirebaseAuth
import OSLog
import ImageIO
import UniformTypeIdentifiers
import FirebaseFirestore

enum PawlyVideoUploadStage: Sendable, Equatable {
    case authorizing, sending(Int), processing, registering
}

private final class PawlyVideoTransfer: NSObject, URLSessionTaskDelegate {
    let report: @Sendable (PawlyVideoUploadStage) -> Void
    init(_ report: @escaping @Sendable (PawlyVideoUploadStage) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64)
    {
        guard totalBytesExpectedToSend > 0 else { return }
        let percent = Int(100 * totalBytesSent / totalBytesExpectedToSend)
        report(percent >= 100 ? .processing : .sending(percent))
    }
}

struct PawlyCloudinaryUploader: Sendable {
    private let setting: @Sendable (String) -> String
    private let send: (@Sendable (URLRequest) async throws -> (Data, URLResponse))?

    init(
        setting: @escaping @Sendable (String)
            -> String = { Bundle.main.object(forInfoDictionaryKey: $0) as? String ?? "" },
        send: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil
    ) {
        self.setting = setting
        self.send = send
    }

    static func indexID(for url: String) -> String {
        SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func uploadImage(_ data: Data, folder: String, ownerUID: String) async throws -> String {
        let contract = try configuration(resource: "image", folder: folder, owner: ownerUID)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary) else { throw PawlyMediaError.invalidImage }
        let bytes = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PawlyMediaError.invalidImage
        }
        CGImageDestinationAddImage(
            output,
            thumbnail,
            [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary
        )
        guard CGImageDestinationFinalize(output) else { throw PawlyMediaError.invalidImage }
        guard bytes.length <= 8 * 1024 * 1024 else { throw PawlyMediaError.imageTooLarge }
        return try await upload(contract, data: bytes as Data, mime: "image/jpeg", owner: ownerUID)
    }

    func uploadVideo(_ data: Data, folder: String, ownerUID: String) async throws -> String {
        let contract = try configuration(resource: "video", folder: folder, owner: ownerUID)
        let format = try PawlyUploadContract.videoFormat(data)
        return try await upload(contract, data: data, mime: format.mime, owner: ownerUID)
    }

    func uploadDiaryVideo(file: URL, original: URL, owner: String,
                          report: @escaping @Sendable (PawlyVideoUploadStage) -> Void) async throws -> String
    {
        let contract = try configuration(resource: "video", folder: "diary-videos", owner: owner)
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        let format = try PawlyUploadContract.videoFormat(bytes)
        // Re-exporting the same clip can produce different MP4 bytes. Cache by the original.
        let source = try file == original ? bytes : Data(contentsOf: original, options: .mappedIfSafe)
        return try await upload(contract, data: bytes, mime: format.mime, owner: owner,
                                file: file, original: source, report: report)
    }

    private func configuration(resource: String, folder: String, owner: String) throws -> PawlyUploadContract {
        #if DEBUG
            if setting("PAWLY_BACKEND_URL") == PawlyUploadContract.stagingOrigin,
               setting("PawlyFirebaseProject") == "pawly-staging-avilmar625"
            {
                return try PawlyUploadContract(
                    cloud: "",
                    resource: resource,
                    folder: folder,
                    owner: owner,
                    staging: true
                )
            }
        #endif
        return try PawlyUploadContract(cloud: setting("CLOUDINARY_CLOUD_NAME"),
                                       resource: resource, folder: folder, owner: owner)
    }

    private func upload(_ contract: PawlyUploadContract, data: Data, mime: String,
                        owner: String, file: URL? = nil, original: Data? = nil,
                        report: @escaping @Sendable (PawlyVideoUploadStage) -> Void = { _ in }) async throws -> String
    {
        guard Auth.auth().currentUser?.uid == owner else { throw PawlyStoreError.notSignedIn }
        guard let backend = URL(string: setting("PAWLY_BACKEND_URL")) else { throw PawlyMediaError.notConfigured }
        let digest = SHA256.hash(data: original ?? data).map { String(format: "%02x", $0) }.joined()
        let key = "\(contract.endpoint)/\(contract.folder)/\(digest)"
        report(.authorizing)
        return try await PawlyUploadCache.shared.resolve(key: key) {
            guard let user = Auth.auth().currentUser, user.uid == owner else { throw PawlyStoreError.notSignedIn }
            let token = try await user.getIDToken()
            var request = try contract.request(
                backend: backend,
                token: token,
                data: file != nil && send == nil ? nil : data,
                mime: mime
            )
            try await PawlyAppCheck.attach(to: &request)
            try Task.checkCancellation()
            let (responseData, response): (Data, URLResponse)
            report(.sending(0))
            if let send {
                (responseData, response) = try await send(request)
            } else if let file {
                (responseData, response) = try await URLSession.shared.upload(
                    for: request, fromFile: file, delegate: PawlyVideoTransfer(report)
                )
            } else {
                (responseData, response) = try await URLSession.shared.data(for: request)
            }
            guard let http = response as? HTTPURLResponse else { throw PawlyMediaError.invalidResponse }
            guard (200 ..< 300).contains(http.statusCode) else { throw PawlyMediaError.uploadFailed(http.statusCode) }
            return try contract.asset(from: responseData)
        } index: { asset in
            report(.registering)
            guard Auth.auth().currentUser?.uid == owner else { throw PawlyStoreError.notSignedIn }
            let recordKey = Self.indexID(for: asset.secure_url)
            let ref = Firestore.firestore().collection("cloudinaryAssets").document(recordKey)
            do {
                try await ref.setData(["uid": owner, "publicId": asset.public_id, "resourceType": contract.resource,
                                       "secureUrl": asset.secure_url, "createdAt": FieldValue.serverTimestamp()])
            } catch {
                // The owner index is create-only. A prior write may have committed before losing its response.
                let issue = error as NSError
                Logger(subsystem: "com.alexvilarrubla.pawly", category: "Media")
                    .notice(
                        "Asset registration failed in \(issue.domain, privacy: .public), code \(issue.code, privacy: .public), type \(contract.resource, privacy: .public)"
                    )
                if issue.domain == FirestoreErrorDomain && [
                    FirestoreErrorCode.unavailable.rawValue,
                    FirestoreErrorCode.unauthenticated.rawValue
                ].contains(issue.code) { throw error }
                guard let existing = try? await ref.getDocument(source: .server),
                      existing.get("uid") as? String == owner,
                      existing.get("publicId") as? String == asset.public_id,
                      existing.get("secureUrl") as? String == asset.secure_url
                else { throw PawlyMediaError.indexFailed }
            }
        }
    }
}
