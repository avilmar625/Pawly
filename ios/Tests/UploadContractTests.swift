import Foundation

@main enum UploadContractTests {
    static func main() throws {
        for missing in ["", "  ", "$(CLOUDINARY_CLOUD_NAME)"] {
            do {
                _ = try PawlyUploadContract(cloud: missing, resource: "image", folder: "post-photos", owner: "owner")
                preconditionFailure("An unconfigured build must not create upload requests")
            } catch PawlyMediaError.notConfigured {}
        }
        let staging = try PawlyUploadContract(
            cloud: "", resource: "image", folder: "pet-photos", owner: "owner", staging: true
        )
        let key = "pawly/pet-photos/owner/" + UUID().uuidString.lowercased()
        let media = PawlyUploadContract.stagingOrigin + "/v1/staging-media/" + key + ".jpg"
        func testResponse(_ url: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["resource_type": "image", "public_id": key, "secure_url": url])
        }
        let stored = try staging.asset(from: testResponse(media))
        precondition(stored.public_id == key)
        for link in [media + "?x", media + ".mp4", media.replacingOccurrences(of: "-staging", with: ""),
                     media.replacingOccurrences(of: "/owner/", with: "/other/")]
        {
            precondition((try? staging.asset(from: testResponse(link))) == nil)
        }
        let normal = try PawlyUploadContract(cloud: "cloud", resource: "image", folder: "pet-photos", owner: "owner")
        precondition((try? normal.asset(from: testResponse(media))) == nil)
        let contract = try PawlyUploadContract(
            cloud: " cloud ",
            resource: "image",
            folder: "post-photos",
            owner: "owner"
        )
        let request = try contract.request(
            backend: URL(string: "https://media.example")!,
            token: "test",
            data: Data([0]),
            mime: "image/jpeg"
        )
        precondition(request.url?.absoluteString == "https://media.example/v1/media/upload/post-photos")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer test" && request
            .httpBody == Data([0]))
        func response(
            _ owner: String,
            type: String = "image",
            url: String = "https://res.cloudinary.com/cloud/image/upload/v1/pawly/post-photos/owner/asset.jpg"
        ) -> Data {
            try! JSONSerialization.data(withJSONObject: [
                "public_id": "pawly/post-photos/\(owner)/asset",
                "resource_type": type,
                "secure_url": url
            ])
        }
        let asset = try contract.asset(from: response("owner"))
        precondition(asset.public_id == "pawly/post-photos/owner/asset")
        for data in [response("owner2"), response("owner", type: "video"), response("owner", url: "http://example.org"),
                     response("owner", url: "https://example.org/cloud/image/upload/pawly/post-photos/owner/asset.jpg"),
                     response(
                         "owner",
                         url: "https://res.cloudinary.com/other/image/upload/pawly/post-photos/owner/asset.jpg"
                     ), Data()]
        {
            precondition((try? contract.asset(from: data)) == nil)
        }
        for folder in ["diary-videos", "pet-videos"] {
            let video = try PawlyUploadContract(cloud: "cloud", resource: "video", folder: folder, owner: "owner")
            precondition(video.folder == "pawly/" + folder + "/owner")
            precondition((
                try? PawlyUploadContract(cloud: "cloud", resource: "image", folder: folder, owner: "owner")
            ) ==
                nil)
        }
        let original = URL(string: asset.secure_url)!
        let thumbnail = PawlyImagePreview.url(original, width: 360)
        precondition(thumbnail.path == "/cloud/image/upload/c_limit,w_360,q_auto/v1/pawly/post-photos/owner/asset.jpg")
        precondition(PawlyImagePreview.url(thumbnail, width: 360) == thumbnail)
        for link in [
            "https://res.cloudinary.com/cloud/image/upload/s--private--/v1/pawly/post-photos/user/file.jpg",
            "https://res.cloudinary.com/cloud/image/authenticated/v1/pawly/post-photos/user/file.jpg",
            "https://example.com/cloud/image/upload/v1/pawly/photo.jpg",
            asset.secure_url + "?token=private"
        ] {
            let url = URL(string: link)!
            precondition(PawlyImagePreview.url(url, width: 128) == url)
        }
        let movie = URL(string: "https://res.cloudinary.com/cloud/video/upload/v1/pawly/post-videos/a/clip.mp4")!
        precondition(PawlyVideoPoster.url(for: movie)?
            .path == "/cloud/video/upload/c_limit,w_640,q_auto/v1/pawly/post-videos/a/clip.jpg")
        precondition(PawlyVideoPoster
            .url(for: URL(string: "https://res.cloudinary.com/cloud/video/upload/s--private--/clip.mp4")!) == nil)
        for (brand, ext) in [("qt  ", "mov"), ("isom", "mp4"), ("3gp4", "3gp")] {
            let format = try PawlyUploadContract.videoFormat(Data(("0000ftyp" + brand).utf8))
            precondition(format.ext == ext)
        }
        precondition((try? PawlyUploadContract.videoFormat(Data())) == nil)
        precondition((try? PawlyUploadContract(cloud: "", resource: "image", folder: "post-photos", owner: "id")) ==
            nil)
        print("Cloudinary request, response ownership and video types passed")
    }
}
