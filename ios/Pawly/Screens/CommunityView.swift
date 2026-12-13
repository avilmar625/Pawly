import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct CommunityView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var iconSize: CGFloat = 20
    private var heading: some View {
        Text("La comunidad").font(.title2.bold()).foregroundStyle(PawlyColors.ink).accessibilityAddTraits(.isHeader)
    }
    @StateObject private var store = PawlyCommunityStore()
    @EnvironmentObject private var pets: PawlyPetStore
    @EnvironmentObject private var pushRouter: PawlyPushRouter
    @State private var composer = false
    @State private var filter = PawlyFeedFilter()
    @State private var searching = false
    @State private var composerCategory = "STORY"
    @State private var people = false
    @State private var inbox = false
    @State private var inboxConversationID: String?
    @State private var notifications = false
    @State private var comments: PawlyFeedPost?
    @State private var highlightedCommentID: String?
    @State private var lastHandledPushID: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 13) {
                    if typeSize.isAccessibilitySize { heading.frame(maxWidth: .infinity, alignment: .leading) }
                    HStack(spacing: 8) {
                        if !typeSize.isAccessibilitySize { heading
                            Spacer(minLength: 4)
                        }
                        Button { notifications = true } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "bell")
                                    .font(.system(size: min(iconSize, 34), weight: .semibold))
                                    .foregroundStyle(PawlyColors.primary)
                                    .frame(
                                        width: typeSize.isAccessibilitySize ? 58 : 44,
                                        height: typeSize.isAccessibilitySize ? 58 : 44
                                    )
                                    .background(PawlyColors.mint, in: Circle())
                                if store.unreadNotificationCount > 0 {
                                    Text(store
                                        .unreadNotificationCount > 99 ? "99+" : "\(store.unreadNotificationCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Color.red, in: Capsule())
                                        .offset(x: 3, y: -3)
                                }
                            }
                        }
                        .accessibilityLabel("Avisos de Comunidad, \(store.unreadNotificationCount) sin leer")

                        Button { inbox = true } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.system(size: min(iconSize, 34), weight: .semibold))
                                    .foregroundStyle(PawlyColors.primary)
                                    .frame(
                                        width: typeSize.isAccessibilitySize ? 58 : 44,
                                        height: typeSize.isAccessibilitySize ? 58 : 44
                                    )
                                    .background(PawlyColors.mint, in: Circle())
                                if store.unreadMessageCount > 0 {
                                    Text(store.unreadMessageCount > 99 ? "99+" : "\(store.unreadMessageCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Color.red, in: Capsule())
                                        .offset(x: 3, y: -3)
                                }
                            }
                        }
                        .accessibilityLabel("Mensajes, \(store.unreadMessageCount) sin leer")

                        .accessibilityIdentifier(typeSize
                            .isAccessibilitySize ? "community.inbox.large" : "community.inbox")

                        Button { people = true } label: {
                            Label("Buscar personas", systemImage: "magnifyingglass").labelStyle(.iconOnly)
                                .font(.system(size: min(
                                    iconSize,
                                    34
                                ))).frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    let actionLayout = typeSize
                        .isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    actionLayout {
                        Button { composerCategory = "STORY"
                            composer = true
                        } label: {
                            if typeSize.isAccessibilitySize {
                                Text("Crear publicación").font(.headline).frame(maxWidth: .infinity)
                            } else { Label("Crear publicación", systemImage: "plus") }
                        }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14))
                            .tint(PawlyColors.accentFill)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        HStack {
                            Button { searching.toggle()
                                if !searching { filter.query = "" }
                            } label: {
                                Label("Buscar publicaciones", systemImage: "text.magnifyingglass").labelStyle(.iconOnly)
                            }
                            Menu {
                                Picker("Tipo", selection: $filter.category) {
                                    Text("Todas las categorías").tag("")
                                    Text("Historia").tag("STORY")
                                    Text("Adopción").tag("ADOPTION")
                                    Text("Perdido").tag("LOST")
                                    Text("Encontrado").tag("FOUND")
                                    Text("Acogida").tag("FOSTER")
                                }
                                Picker("Ordenar", selection: $filter.order) {
                                    ForEach(PawlyFeedOrder.allCases, id: \.self) {
                                        Text(LocalizedStringKey($0.rawValue)).tag($0)
                                    }
                                }
                                Button("Restablecer filtros") { filter = PawlyFeedFilter() }

                            } label: { Label(
                                "Filtrar",
                                systemImage: filter == PawlyFeedFilter() ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                            ).labelStyle(.iconOnly) }
                        }
                    }
                    if let status = store
                        .statusMessage { Text(LocalizedStringKey(status)).font(.caption).foregroundStyle(.red) }
                    if searching {
                        HStack {
                            TextField("Buscar publicaciones", text: $filter.query).textFieldStyle(.roundedBorder)
                            Button { filter.query = "" } label: {
                                Label("Borrar", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                            }
                        }
                    }
                    if let issue = store.feedError {
                        Text(LocalizedStringKey(issue)).foregroundStyle(.secondary)
                        Button("Reintentar") { store.listenFeed() }
                    } else if !store.feedPrivacyReady || store.feedLoading { ProgressView() }
                    else if filter != PawlyFeedFilter() {
                        PawlyFeedBrowser(filter: filter, store: store, start: nil) { comments = $0 }.id(filter)
                    } else {
                        if store.posts.isEmpty && store.feedCursor == nil { Text("Todavía no hay historias") }
                        ForEach(store.posts) { post in
                            FeedPostCard(
                                post: post,
                                onLike: {
                                    Task {
                                        do {
                                            try await store.toggleLike(post)
                                        } catch {
                                            store.statusMessage = PawlyServiceMessage.key(for: error)
                                        }
                                    }
                                },
                                onComment: { comments = post }
                            )
                        }
                        if let cursor = store.feedCursor {
                            PawlyFeedBrowser(filter: filter, store: store, start: cursor) { comments = $0 }
                                .id(cursor.documentID)
                        }
                    }
                }.padding(15)
            }.background(PawlyColors.canvas).navigationBarHidden(true)
                .onAppear {
                    store.listenFeed()
                    store.listenChats()
                    store.listenNotifications()
                    if let destination = pushRouter.destination {
                        Task {
                            await handlePushDestination(destination)
                        }
                    }
                }
                .onDisappear {
                    store.stopFeed()
                    store.stopChats()
                }
                .onChange(of: pushRouter.destination?.id) { _ in
                    guard let destination = pushRouter.destination else { return }
                    Task {
                        await handlePushDestination(destination)
                    }
                }
                .sheet(isPresented: $composer) {
                    PostComposerSheet(initialCategory: composerCategory) { text, pet, category, imageURL, videoURL, mention in
                        _ = try await store.publish(
                            text: text,
                            petName: pet,
                            category: category,
                            imageURL: imageURL,
                            videoURL: videoURL,
                            mention: mention
                        )
                    }
                }
                .sheet(item: $comments) { post in CommentsView(
                    store: store,
                    post: post,
                    highlightedCommentID: highlightedCommentID
                ) }
                .sheet(isPresented: $people) { PeopleSearchSheet(store: store) }
                .sheet(isPresented: $inbox, onDismiss: {
                    inboxConversationID = nil
                    Task {
                        await store.refreshUnreadMessageCounts()
                    }
                }) { MessagesView(initialConversationID: inboxConversationID) }
                .sheet(isPresented: $notifications) { PawlyNotificationsView() }
        }
    }

    @MainActor private func handlePushDestination(_ destination: PawlyPushDestination) async {
        guard lastHandledPushID != destination.id else { return }
        lastHandledPushID = destination.id
        switch destination.type {
        case "MESSAGE":
            inboxConversationID = destination.relatedID.isEmpty ? nil : destination.relatedID
            inbox = true
        case "FOLLOW":
            notifications = true
        case "LIKE", "COMMENT", "LOST_PET":
            guard !destination.relatedID.isEmpty else {
                notifications = true
                pushRouter.consume(destination.id)
                return
            }
            do {
                if let post = try await store.loadPost(destination.relatedID) {
                    highlightedCommentID = destination.type == "COMMENT" ? destination.sourceEventID : nil
                    comments = post
                } else {
                    notifications = true
                    store.statusMessage = "La publicación ya no está disponible."
                }
            } catch {
                notifications = true
                store.statusMessage = PawlyServiceMessage.key(for: error)
            }
        default:
            notifications = true
        }
        pushRouter.consume(destination.id)
    }
}
