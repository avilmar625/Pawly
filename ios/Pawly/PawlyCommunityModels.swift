import Foundation
import CoreLocation

struct PawlyFeedPost: Identifiable {
    var id: String
    var authorId: String
    var authorName: String
    var authorPhoto: String
    var petName: String
    var text: String
    var imageURL: String
    var videoURL: String
    var category: String
    var likeCount: Int
    var commentCount: Int
    var likedByMe: Bool
    var createdAt: Date?
    var mentionID: String?
    var areaChanged = false
    var lostLatCell: Int?
    var lostLonCell: Int?
    var publishedPoint: CLLocationCoordinate2D? {
        guard !areaChanged, let lat = lostLatCell, let lon = lostLonCell, (-9000 ... 9000).contains(lat),
              (-18000 ... 18000).contains(lon) else { return nil }
        return .init(latitude: Double(lat) / 100, longitude: Double(lon) / 100)
    }
}
struct PawlyPublicUser: Identifiable {
    var id: String
    var username: String
    var displayName: String
    var bio: String
    var photoURL: String
    var followersCount: Int
    var following: Bool
}
struct PawlyLostPetSubscription {
    var updatedAt: Date?
    var enabled: Bool
    var radiusKm: Int
    var latitude: Double
    var longitude: Double
}
struct PawlyBlockedUser: Identifiable {
    var id: String
    var username: String
    var displayName: String
}
struct PawlyFeedComment: Identifiable {
    var id: String
    var authorId: String
    var authorName: String
    var text: String
    var createdAt: Date?
    var threadID: String? = nil
    var replyToName: String? = nil
    var replyCount: Int = 0
}
struct PawlyChat: Identifiable {
    var id: String
    var otherUserID: String
    var otherUserName: String
    var lastMessage: String
    var updatedAt: Date?
    var unreadCount: Int = 0
}
struct PawlyChatMessage: Identifiable {
    var fileKind = ""
    var partCount = 0
    var sharedProfileUID: String? = nil
    var id: String
    var senderID: String
    var text: String
    var imageURL: String
    var videoURL: String
    var readBy: [String]
    var createdAt: Date?
}

enum PawlyCommunityError: LocalizedError {
    case notSignedIn, verifyEmail, invalidPost, invalidComment, invalidMessage, userNotFound, blocked, notParticipant
    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Inicia sesión para continuar."
        case .verifyEmail: return "Verifica tu correo electrónico para utilizar esta función."
        case .invalidPost: return "Escribe una publicación de hasta 2000 caracteres."
        case .invalidComment: return "El comentario debe tener entre 1 y 1000 caracteres."
        case .invalidMessage: return "Escribe un mensaje de hasta 2000 caracteres."
        case .userNotFound: return "No se ha encontrado ese usuario público de Pawly."
        case .blocked: return "No puedes contactar con una cuenta bloqueada."
        case .notParticipant: return "No formas parte de esta conversación."
        }
    }
}

enum PawlyLostPetError: LocalizedError {
    case invalidSubscription
    case invalidLocation
    var errorDescription: String? {
        switch self {
        case .invalidSubscription: return "La configuración de alertas o el radio seleccionado no son válidos."
        case .invalidLocation: return "No se ha podido validar la ubicación aproximada del aviso."
        }
    }
}
