import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlyPostBody: View {
    let post: PawlyFeedPost
    @State private var mentioned: PawlyPublicUser?
    var body: some View {
        let link = PawlyMapPoint.sharedURL(in: post.text)
        let body = link == nil ? post.text : post.text.components(separatedBy: .newlines).dropLast()
            .joined(separator: "\n")
        let (caption, song) = PawlySong.split(body)
        VStack(alignment: .leading, spacing: 4) {
            if let song { PawlySongCard(song: song) }
            if !caption.isEmpty { Text(verbatim: caption) }
            if let url = link {
                let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "q" })?.value
                Link(destination: url) {
                    if let name,
                       !name
                           .isEmpty { Label { Text(verbatim: name) } icon: { Image(systemName: "mappin.circle.fill") } }
                    else { Label("Ubicación", systemImage: "mappin.circle.fill") }
                }
            }
            if let mentioned {
                NavigationLink { PawlyPublicProfile(userID: mentioned.id) } label: {
                    Text(verbatim: "@" + mentioned.username)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .task(id: post.mentionID) {
                mentioned = nil
                guard let id = post.mentionID else { return }
                let document = try? await Firestore.firestore().collection("users").document(id)
                    .getDocument(source: .server)
                guard !Task.isCancelled, let data = document?.data(), data["isPublic"] as? Bool == true,
                      let username = data["username"] as? String else { return }
                mentioned = PawlyPublicUser(
                    id: id,
                    username: username,
                    displayName: data["displayName"] as? String ?? username,
                    bio: "",
                    photoURL: "",
                    followersCount: 0,
                    following: false
                )
            }
    }
}
