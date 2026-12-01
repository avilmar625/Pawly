package com.pawly.app

data class PawlyUser(
    val uid: String = "",
    val username: String = "",
    val usernameLower: String = "",
    val displayName: String = "",
    val bio: String = "",
    val photoUrl: String = "",
    val isPublic: Boolean = false,
    val followersCount: Long = 0,
    val followingCount: Long = 0,
    val accountType: String = "personal",
    val professionalCategory: String = "",
    val professionalLocation: String = "",
    val professionalDescription: String = "",
    val professionalContact: String = "",
    val professionalContactPublic: Boolean = false,
    /** Set only by Pawly moderators after an identity/entity review. */
    val isVerified: Boolean = false
)

data class PawlyDog(
    val id: String = "",
    val name: String = "",
    val breed: String = "",
    val age: String = "",
    val description: String = "",
    val traits: List<String> = emptyList(),
    val photoUrl: String = "",
    val species: String = "Perro"
)

data class PawlyPost(
    val id: String = "",
    val authorId: String = "",
    val authorName: String = "",
    val authorPhoto: String = "",
    val dogName: String = "",
    val text: String = "",
    val imageUrl: String = "",
    val videoUrl: String = "",
    val likeCount: Long = 0,
    val commentCount: Long = 0,
    val likedByMe: Boolean = false,
    val createdAt: Long = 0,
    val category: String = "STORY"
)

data class PawlyComment(
    val id: String = "",
    val authorId: String = "",
    val authorName: String = "",
    val text: String = "",
    val createdAt: Long = 0
)

data class PawlyConversation(
    val id: String = "",
    val participants: List<String> = emptyList(),
    val otherUserId: String = "",
    val otherUserName: String = "",
    val lastMessage: String = "",
    val updatedAt: Long = 0,
    val otherUserPhoto: String = "",
    val unreadCount: Int = 0
)

data class PawlyMessage(
    val id: String = "",
    val senderId: String = "",
    val text: String = "",
    val createdAt: Long = 0,
    val imageUrl: String = "",
    val videoUrl: String = "",
    val fileKind: String = "",
    val partCount: Int = 0,
    val readBy: List<String> = emptyList()
)

data class PawlyBlockedUser(val uid: String, val displayName: String, val username: String)

data class PawlyReport(val id: String, val reporterId: String, val targetId: String, val targetType: String, val reason: String, val status: String)


data class PawlyNotification(
    val id: String = "",
    val actorId: String = "",
    val actorName: String = "",
    val type: String = "",
    val message: String = "",
    val relatedId: String = "",
    val createdAt: Long = 0,
    val read: Boolean = false
)


/** A community-submitted place; only approved records are visible to everyone. */
data class PawlyCommunityPlace(
    val id: String,
    val name: String,
    val category: String,
    val location: String,
    val description: String,
    val authorUid: String,
    val createdAt: Long,
    val latitude: Double? = null,
    val longitude: Double? = null,
    val status: String = "approved"
)

data class PawlyContactMatch(
    val uid: String,
    val displayName: String,
    val username: String,
    val photoUrl: String
)

/** A participant shown only to the organizer of the event. */
data class PawlyEventAttendee(
    val uid: String,
    val displayName: String,
    val username: String = "",
    val photoUrl: String = ""
)

data class PawlyEventAttendeePage(
    val attendees: List<PawlyEventAttendee>,
    val nextPageToken: String
)


/** Consent and verification state for private phone-contact discovery. */
data class PawlyPhoneDiscoveryStatus(
    val verified: Boolean = false,
    val enabled: Boolean = false,
    val testNumber: Boolean = false
)
