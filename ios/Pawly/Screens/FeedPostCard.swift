import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

extension PawlyFeedPost {
    var categoryCaption: Text {
        let key: LocalizedStringKey
        switch category {
        case "STORY": key = "Historia"
        case "ADOPTION": key = "Adopción"
        case "LOST": key = "Perdido"
        case "FOUND": key = "Encontrado"
        case "FOSTER": key = "Acogida"
        default: key = LocalizedStringKey(category)
        }
        return petName.isEmpty ? Text(key) : Text("\(petName) · \(Text(key))")
    }
}

struct FeedPostCard: View {
    let post: PawlyFeedPost
    var onLike: () -> Void
    var onComment: () -> Void
    var onEdited: (PawlyFeedPost) -> Void = { _ in }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                NavigationLink { PawlyPublicProfile(userID: post.authorId) } label: {
                    HStack {
                        PawlyChatAvatar(userID: post.authorId, name: post.authorName)
                        Text(verbatim: post.authorName).font(.subheadline.weight(.semibold))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    post.categoryCaption.font(.caption).foregroundStyle(PawlyColors.muted)
                }
                Spacer()
                if let d = post
                    .createdAt
                {
                    Text(d.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            PawlyPostBody(post: post)
            if !post.imageURL.isEmpty, let url = URL(string: post.imageURL) {
                PawlyThumbnail(url: url, width: 1080)
                    .frame(maxWidth: .infinity).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 14))
                    .pawlyPhoto(url).accessibilityIdentifier("feed.photo")
            }
            if !post.videoURL.isEmpty, let url = URL(string: post.videoURL) {
                PawlyVideoPreview(url: url, inline: true).frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            if post.category == "LOST" { PawlyLostPostActions(post: post, onEdited: onEdited) }
            HStack(spacing: 20) { Button(action: onLike) { Label(
                "\(post.likeCount)",
                systemImage: post.likedByMe ? "heart.fill" : "heart"
            ) }.foregroundStyle(post.likedByMe ? .pink : PawlyColors.muted)
            Button(action: onComment) { Label("\(post.commentCount)", systemImage: "bubble.right") }
                .foregroundStyle(PawlyColors.muted)
            }
            .font(.subheadline.weight(.semibold))
        }.padding(15).background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 19))
    }
}
