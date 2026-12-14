import XCTest
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import UIKit
@testable import Pawly

final class PawlyMediaIntegrationTests: XCTestCase {
    #if DEBUG
        func testMonitoringIsLimitedToStagingProjectAndOrigin() {
            let staging = "pawly-staging-avilmar625"
            let origin = "pawly-api-staging.alexvilarrubla619.workers.dev"
            let url = URL(string: "https://" + origin + "/v1/me/relationships")
            XCTAssertTrue(PawlyAppCheck.allowsMonitoring(url, project: staging))
            XCTAssertFalse(PawlyAppCheck.allowsMonitoring(url, project: "pawly-83dca"))
            for other in ["http://" + origin, "https://" + origin + ".invalid",
                          "https://pawly-api.alexvilarrubla619.workers.dev", "https://" + origin + ":8080"]
            {
                XCTAssertFalse(PawlyAppCheck.allowsMonitoring(URL(string: other), project: staging))
            }
        }

        @MainActor func testStagingPhotoRetainsTheOwnerIndexWithoutACloudinaryName() async throws {
            guard PawlyApp.usesLocalEmulators, FirebaseApp.app()?.options.projectID == "demo-pawly" else {
                throw XCTSkip("Local Firebase emulators required")
            }
            let uid = try await Auth.auth().signInAnonymously().user.uid
            defer { try? Auth.auth().signOut() }
            let origin = PawlyUploadContract.stagingOrigin
            let key = "pawly/pet-photos/" + uid + "/" + UUID().uuidString.lowercased()
            let link = origin + "/v1/staging-media/" + key + ".jpg"
            let uploader = PawlyCloudinaryUploader(setting: { key in
                switch key {
                case "PAWLY_BACKEND_URL": return origin
                case "PawlyFirebaseProject": return "pawly-staging-avilmar625"
                default: return ""
                }
            }) { request in
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(url.absoluteString, origin + "/v1/media/upload/pet-photos")
                XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
                let data = try JSONSerialization.data(withJSONObject: [
                    "resource_type": "image", "public_id": key, "secure_url": link
                ])
                return (
                    data,
                    try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                )
            }
            let photo = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { _ in }
            let saved = try await uploader.uploadImage(photo, folder: "pet-photos", ownerUID: uid)
            XCTAssertEqual(saved, link)
            let doc = try await Firestore.firestore().collection("cloudinaryAssets")
                .document(PawlyCloudinaryUploader.indexID(for: saved)).getDocument(source: .server)
            XCTAssertEqual(doc.get("uid") as? String, uid)
            XCTAssertEqual(doc.get("publicId") as? String, key)
        }
    #endif

    @MainActor func testPreparedImageAndVideoReceiveSeparateOwnerIndexes() async throws {
        guard FirebaseApp.app()?.options.projectID == "demo-pawly", PawlyApp.usesLocalEmulators else {
            throw XCTSkip("This test requires local Firebase emulators")
        }
        let uid = try await Auth.auth().signInAnonymously().user.uid
        defer { try? Auth.auth().signOut() }
        let uploader = PawlyCloudinaryUploader(setting: { key in
            key == "PAWLY_BACKEND_URL" ? "https://worker.example" : "fixture"
        }) { request in
            let endpoint = try XCTUnwrap(request.url)
            let folder = endpoint.lastPathComponent
            XCTAssertEqual(endpoint.host, "worker.example")
            XCTAssertEqual(endpoint.path, "/v1/media/upload/" + folder)
            XCTAssertTrue(["post-photos", "message-videos"].contains(folder))
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
            let image = folder == "post-photos"
            let kind = image ? "image" : "video"
            let path = "pawly/" + folder + "/" + uid + "/fixture"
            let url = "https://res.cloudinary.com/fixture/" + kind + "/upload/v1/" + path + (image ? ".jpg" : ".mp4")
            let body = try XCTUnwrap(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), image ? "image/jpeg" : "video/mp4")
            if image {
                XCTAssertTrue(body.starts(with: [0xff, 0xd8, 0xff]))
            } else {
                XCTAssertEqual(body, Data("0000ftypisom".utf8))
            }
            let response = try JSONSerialization.data(withJSONObject: [
                "public_id": path,
                "resource_type": kind,
                "secure_url": url
            ])
            return (
                response,
                try XCTUnwrap(HTTPURLResponse(url: endpoint, statusCode: 200, httpVersion: nil, headerFields: nil))
            )
        }
        let sourceImage = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).pngData { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        let image = try await uploader.uploadImage(sourceImage, folder: "post-photos", ownerUID: uid)
        let video = try await uploader.uploadVideo(Data("0000ftypisom".utf8), folder: "message-videos", ownerUID: uid)
        for (url, kind) in [(image, "image"), (video, "video")] {
            let index = Firestore.firestore().collection("cloudinaryAssets")
                .document(PawlyCloudinaryUploader.indexID(for: url))
            let saved = try await index.getDocument(source: .server)
            XCTAssertEqual(saved.get("uid") as? String, uid)
            XCTAssertEqual(saved.get("resourceType") as? String, kind)
            XCTAssertEqual(saved.get("secureUrl") as? String, url)
        }
    }
}
