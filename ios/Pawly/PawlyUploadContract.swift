import Foundation

enum PawlyMediaError: LocalizedError {
    case notConfigured, invalidConfiguration, invalidFolder, invalidImage, unsupportedVideo
    case imageTooLarge, videoTooLong, videoTooLarge, invalidResponse, indexFailed, uploadFailed(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Falta configurar el servicio multimedia de Pawly."
        case .invalidConfiguration: return "El nombre de Cloudinary no es válido."
        case .invalidFolder: return "La carpeta de subida no está permitida."
        case .invalidImage: return "No se ha podido leer la imagen seleccionada."
        case .unsupportedVideo: return "Selecciona un vídeo MOV, MP4, WebM o 3GP."
        case .imageTooLarge: return "La imagen comprimida supera los 8 MB."
        case .videoTooLong: return "El vídeo debe durar como máximo 60 segundos."
        case .videoTooLarge: return "El vídeo supera el límite de 40 MB."
        case .invalidResponse: return "Cloudinary ha devuelto un recurso fuera de la carpeta esperada."
        case .indexFailed: return "El archivo ha llegado a Cloudinary, pero no se ha podido registrar su propietario."
        case .uploadFailed(let code): return "Cloudinary ha rechazado la subida (HTTP \(code)). Comprueba el formato e inténtalo de nuevo."
        }
    }
}

struct PawlyUploadContract {
    let endpoint: URL
    static let stagingOrigin = "https://pawly-api-staging.alexvilarrubla619.workers.dev"
    private let cloudName: String
    private let staging: Bool
    let folder: String
    let category: String
    let resource: String

    init(cloud: String, resource: String, folder: String, owner: String, staging: Bool = false) throws {
        let cloud = cloud.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cloudName = cloud
        self.category = folder
        self.staging = staging
        if staging {
            guard let worker = URL(string: Self.stagingOrigin) else { throw PawlyMediaError.invalidConfiguration }
            endpoint = worker.appendingPathComponent("v1/media/upload").appendingPathComponent(folder)
        } else {
            guard !cloud.isEmpty, !cloud.contains("$(") else { throw PawlyMediaError.notConfigured }
            guard cloud.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil,
                  let url = URL(string: "https://api.cloudinary.com/v1_1/\(cloud)/\(resource)/upload") else
            {
                throw PawlyMediaError.invalidConfiguration
            }
            endpoint = url
        }
        let imageFolders = [
            "profile-photos",
            "dog-photos",
            "pet-photos",
            "post-photos",
            "message-photos",
            "diary-photos"
        ]
        let videoFolders = ["post-videos", "message-videos", "pet-videos", "diary-videos"]
        guard (resource == "image" && imageFolders.contains(folder)) ||
            (resource == "video" && videoFolders.contains(folder)),
            !owner.isEmpty, !owner.contains("/"), !owner.contains("\r"), !owner.contains("\n") else
        {
            throw PawlyMediaError.invalidFolder
        }
        self.resource = resource
        self.folder = "pawly/\(folder)/\(owner)"
    }

    func request(backend: URL, token: String, data: Data?, mime: String) throws -> URLRequest {
        guard !staging || backend.absoluteString == Self.stagingOrigin,
              backend.scheme == "https", backend.host != nil, backend.user == nil, backend.password == nil,
              !token.isEmpty else { throw PawlyMediaError.invalidConfiguration }
        let url = backend.appendingPathComponent("v1/media/upload").appendingPathComponent(category)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(mime, forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        request.timeoutInterval = category == "diary-videos" ? 60 : 360
        return request
    }

    struct Asset: Decodable {
        let public_id: String
        let secure_url: String
        let resource_type: String
    }

    func asset(from data: Data) throws -> Asset {
        guard let asset = try? JSONDecoder().decode(Asset.self, from: data),
              asset.resource_type == resource, asset.public_id.hasPrefix(folder + "/"),
              asset.public_id.count > folder.count + 1, asset.public_id.count <= 255,
              let url = URL(string: asset.secure_url), url.scheme == "https",
              url.port == nil, url.user == nil, url.password == nil else { throw PawlyMediaError.invalidResponse }
        if staging {
            let suffix = String(asset.public_id.dropFirst(folder.count + 1))
            let formats = resource == "image" ? ["jpg"] : ["mp4", "mov", "webm", "3gp"]
            guard UUID(uuidString: suffix) != nil, formats.contains(url.pathExtension),
                  asset.secure_url == Self.stagingOrigin + "/v1/staging-media/" + asset.public_id + "." + url
                      .pathExtension
            else { throw PawlyMediaError.invalidResponse }
            return asset
        }
        guard url.host?.lowercased() == "res.cloudinary.com",
              url.path.hasPrefix("/" + cloudName + "/" + resource + "/upload/"),
              url.path.hasSuffix("/" + asset.public_id) || url.deletingPathExtension().path
                  .hasSuffix("/" + asset.public_id) else
        {
            throw PawlyMediaError.invalidResponse
        }
        return asset
    }

    static func videoFormat(_ data: Data) throws -> (ext: String, mime: String) {
        guard data.count <= 40 * 1024 * 1024 else { throw PawlyMediaError.videoTooLarge }
        if data.starts(with: [0x1a, 0x45, 0xdf, 0xa3]) { return ("webm", "video/webm") }
        guard data.count >= 12, String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self) == "ftyp" else {
            throw PawlyMediaError.unsupportedVideo
        }
        let brand = String(decoding: data.dropFirst(8).prefix(4), as: UTF8.self)
        if brand == "qt  " { return ("mov", "video/quicktime") }
        if brand.hasPrefix("3gp") { return ("3gp", "video/3gpp") }
        return ("mp4", "video/mp4")
    }
}

enum PawlyImagePreview {
    static func url(_ original: URL, width: Int) -> URL {
        guard var parts = URLComponents(url: original, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "res.cloudinary.com",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil, (1 ... 1600).contains(width) else { return original }
        var path = parts.percentEncodedPath.split(separator: "/").map(String.init)
        guard path.count >= 6, path[1] == "image", path[2] == "upload" else { return original }
        let version = path[3]
        let versioned = version.hasPrefix("v") && version.count > 1 && version.dropFirst().allSatisfy(\.isNumber)
        guard path[versioned ? 4 : 3] == "pawly" else { return original }
        path.insert("c_limit,w_\(width),q_auto", at: 3)
        parts.percentEncodedPath = "/" + path.joined(separator: "/")
        return parts.url ?? original
    }
}

enum PawlyVideoPoster {
    static func url(for video: URL) -> URL? {
        guard var components = URLComponents(url: video, resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host == "res.cloudinary.com",
              components.user == nil, components.password == nil, components.query == nil else { return nil }
        var pieces = components.percentEncodedPath.split(separator: "/").map(String.init)
        guard pieces.count >= 4, pieces[1] == "video", pieces[2] == "upload",
              !pieces[3].hasPrefix("s--"), let file = pieces.last else { return nil }
        let base = (file as NSString).deletingPathExtension
        pieces[pieces.count - 1] = base + ".jpg"
        pieces.insert("c_limit,w_640,q_auto", at: 3)
        components.percentEncodedPath = "/" + pieces.joined(separator: "/")
        return components.url
    }
}
