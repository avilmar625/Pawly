import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

private struct PawlyNotice: Identifiable {
    let id: String
    let actorName: String
    let actorID: String
    let type: String
    let message: String
    let createdAt: Date?
    let isRead: Bool
    let postID: String
    let sourceID: String
}

struct PawlyNotificationsView: View {
    @StateObject private var community = PawlyCommunityStore()
    @State private var openedPost: PawlyFeedPost?
    @State private var highlight: String?
    @State private var opening = false
    @State private var loading = true
    @State private var notices: [PawlyNotice] = []
    @State private var message: String?
    @State private var listener: ListenerRegistration?
    private var collection: CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection("notifications")
    }
    var body: some View {
        NavigationStack {
            List {
                if let message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.red) }
                if loading { ProgressView() }
                else if message != nil { Button("Reintentar", action: startListening) }
                else if notices
                    .isEmpty
                {
                    VStack(spacing: 8) {
                        Image(systemName: "bell").font(.largeTitle).foregroundStyle(PawlyColors.primary)
                        Text("Aún no hay avisos").font(.headline)
                        Text("Aquí aparecerán las novedades de Comunidad.").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(
                        .vertical,
                        30
                    ).listRowSeparator(.hidden)
                }
                ForEach(notices) { notice in
                    Button { open(notice) } label: {
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: notice.type == "FOLLOW" ? "person.badge.plus" : notice
                                .type == "COMMENT" ? "text.bubble.fill" : "heart.fill")
                                .foregroundStyle(PawlyColors.primary).frame(width: 36, height: 36).background(
                                    PawlyColors.mint,
                                    in: Circle()
                                )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(LocalizedStringKey(notice.message.isEmpty ? notice.actorName : notice.message))
                                    .font(.subheadline.weight(notice.isRead ? .regular : .semibold))
                                    .foregroundStyle(.primary)
                                Text(notice.createdAt?
                                    .formatted(date: .abbreviated, time: .shortened) ?? "Actividad reciente")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if !notice.isRead { Circle().fill(PawlyColors.primary).frame(width: 8, height: 8) }
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Avisos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Marcar leídos", action: markAllRead).disabled(!notices.contains(where: { !$0.isRead }))
                }
            }
            .sheet(item: $openedPost) { post in CommentsView(
                store: community,
                post: post,
                highlightedCommentID: highlight
            ) }
            .onAppear(perform: startListening).onDisappear { listener?.remove()
                listener = nil
            }
        }
    }
    private func startListening() {
        listener?.remove()
        loading = true
        guard let collection else { loading = false
            message = "Inicia sesión para ver tus avisos."
            return
        }
        listener = collection.order(by: "createdAt", descending: true).limit(to: 60)
            .addSnapshotListener { snapshot, error in
                loading = false
                if let error { DispatchQueue.main.async { message = PawlyServiceMessage.key(for: error) }
                    return
                }
                let loaded = snapshot?.documents.map { doc in
                    PawlyNotice(
                        id: doc.documentID,
                        actorName: doc.get("actorName") as? String ?? "Usuario Pawly",
                        actorID: doc.get("actorId") as? String ?? "",
                        type: doc.get("type") as? String ?? "",
                        message: doc.get("message") as? String ?? "",
                        createdAt: (doc.get("createdAt") as? Timestamp)?.dateValue(),
                        isRead: doc.get("read") as? Bool ?? false,
                        postID: doc.get("relatedId") as? String ?? "",
                        sourceID: doc.get("sourceEventId") as? String ?? ""
                    )
                } ?? []
                DispatchQueue.main.async { notices = loaded
                    message = nil
                }
            }
    }
    private func open(_ notice: PawlyNotice) {
        markRead(notice)
        guard !opening, ["LIKE", "COMMENT", "LOST_PET", "MENTION"].contains(notice.type),
              !notice.postID.isEmpty else { return }
        opening = true
        Task {
            defer { opening = false }
            do {
                if let post = try await community.loadPost(notice.postID) {
                    highlight = notice.type == "COMMENT" && !notice.sourceID.isEmpty ? notice.sourceID : nil
                    openedPost = post
                } else { message = "Esta publicación ya no está disponible." }
            } catch {
                message = PawlyServiceMessage.key(for: error)
            }
        }
    }
    private func markRead(_ notice: PawlyNotice) {
        guard !notice.isRead, let collection else { return }
        collection.document(notice.id)
            .updateData(["read": true]) { error in
                if let error { DispatchQueue.main.async { message = PawlyServiceMessage.key(for: error) }}
            }
    }
    private func markAllRead() {
        guard let collection else { return }
        collection.whereField("read", isEqualTo: false).limit(to: 60).getDocuments { snapshot, error in
            if let error { DispatchQueue.main.async { message = PawlyServiceMessage.key(for: error) }
                return
            }
            let batch = Firestore.firestore().batch()
            snapshot?.documents.forEach { batch.updateData(["read": true], forDocument: $0.reference) }
            batch
                .commit { error in
                    if let error { DispatchQueue.main.async { message = PawlyServiceMessage.key(for: error) }}
                }
        }
    }
}
