import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct MessagesView: View {
    let initialConversationID: String?
    @StateObject private var store = PawlyCommunityStore()

    init(initialConversationID: String? = nil) {
        self.initialConversationID = initialConversationID
    }
    @State private var openedInitialConversation = false
    @State private var pendingChat: PawlyChat?
    @State private var newChat = false
    @State private var selected: PawlyChat?
    var body: some View {
        NavigationStack {
            List {
                if let error = store.statusMessage {
                    Text(LocalizedStringKey(error)).foregroundStyle(.secondary)
                    Button("Reintentar") { store.listenChats() }
                } else if store.chatsLoading { ProgressView() }
                else if store.chats
                    .isEmpty
                {
                    Text("Tu bandeja está vacía. Inicia una conversación con otra persona de Pawly.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.chats) { chat in
                    let unread = store.unreadMessageCounts[chat.id] ?? chat.unreadCount
                    Button {
                        selected = chat
                    } label: {
                        HStack(spacing: 12) {
                            PawlyChatAvatar(userID: chat.otherUserID, name: chat.otherUserName)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(chat.otherUserName)
                                        .font(.headline.weight(unread > 0 ? .bold : .regular))
                                        .foregroundStyle(PawlyColors.ink)
                                    Spacer()
                                    if let updatedAt = chat.updatedAt {
                                        Text(updatedAt.formatted(date: .omitted, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(unread > 0 ? PawlyColors.primary : PawlyColors.muted)
                                    }
                                }
                                HStack(spacing: 8) {
                                    (chat.lastMessage
                                        .isEmpty ? Text("Iniciar conversación") : Text(verbatim: chat.lastMessage))
                                        .font(.caption)
                                        .fontWeight(unread > 0 ? .bold : .regular)
                                        .foregroundStyle(PawlyColors.muted)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if unread > 0 {
                                        Text(unread > 99 ? "99+" : "\(unread)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 7).padding(.vertical, 3)
                                            .background(Color.red, in: Capsule())
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.vertical, 4)
                        .padding(.horizontal, unread > 0 ? 5 : 0)
                        .background(
                            unread > 0 ? PawlyColors.mint.opacity(0.45) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("chat.row")
                }
            }.safeAreaInset(edge: .top, spacing: 0) { PawlyOfflineNotice() }.navigationTitle("Mensajes")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { newChat = true } label: { Label(
                    "Nuevo mensaje",
                    systemImage: "square.and.pencil"
                ).labelStyle(.iconOnly) }.accessibilityIdentifier("chat.new") }}
                .onAppear {
                    store.listenChats()
                    openInitialConversationIfAvailable()
                }
                .onChange(of: store.chats.map(\.id)) { _ in
                    openInitialConversationIfAvailable()
                }
                .onDisappear { store.stopChats() }
                .sheet(isPresented: $newChat, onDismiss: { if let pendingChat { selected = pendingChat
                    self.pendingChat = nil
                } }) {
                    NewChatSheet { person in
                        let id: String
                        if let existing = person.chat { id = existing }
                        else { id = try await store.startConversation(userID: person.id) }
                        pendingChat = PawlyChat(
                            id: id,
                            otherUserID: person.id,
                            otherUserName: person.name,
                            lastMessage: ""
                        )
                    }
                }
                .sheet(item: $selected) { chat in ChatView(store: store, chat: chat) }
        }
    }

    private func openInitialConversationIfAvailable() {
        guard !openedInitialConversation,
              let initialConversationID,
              let chat = store.chats.first(where: { $0.id == initialConversationID }) else { return }
        openedInitialConversation = true
        selected = chat
    }
}
