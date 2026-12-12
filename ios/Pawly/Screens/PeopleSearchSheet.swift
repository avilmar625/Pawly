import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PeopleSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: PawlyCommunityStore
    @State private var query = ""
    @State private var results: [PawlyPublicUser] = []
    @State private var loading = false
    @State private var showContacts = false
    @State private var status: String?
    @State private var blockCandidate: PawlyPublicUser?
    @State private var reportCandidate: PawlyPublicUser?
    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack {
                    TextField("Buscar por nombre de usuario", text: $query).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().textFieldStyle(.roundedBorder).onSubmit { search() }
                    Button("Buscar") { search() }.disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
                }.padding(.horizontal)
                DisclosureGroup(isExpanded: $showContacts) {
                    if showContacts {
                        PawlyContactDiscoveryView { username in
                            showContacts = false
                            query = username
                            if !username.isEmpty { search() }
                        }
                    }
                } label: { Label("Buscar en mis contactos", systemImage: "person.crop.rectangle") }
                    .padding(.horizontal)
                if loading { ProgressView() }
                if let status { Text(status).font(.caption).foregroundStyle(PawlyColors.muted).padding(.horizontal) }
                List(results) { user in
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 10) {
                            if let url = URL(string: user.photoURL),!user.photoURL.isEmpty {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { PawlyAvatarPlaceholder() }
                                    .frame(width: 48, height: 48).clipShape(Circle())
                            } else {
                                PawlyAvatarPlaceholder().frame(width: 48, height: 48)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                NavigationLink { PawlyPublicProfile(userID: user.id) } label: {
                                    Text(verbatim: user.displayName).font(.headline)
                                }
                                Text("@\(user.username) · \(user.followersCount) seguidores").font(.caption)
                                    .foregroundStyle(.secondary)
                                if !user.bio
                                    .isEmpty
                                {
                                    Text(user.bio).font(.caption).foregroundStyle(PawlyColors.muted).lineLimit(2)
                                }
                            }
                        }
                        HStack {
                            Button(user.following ? "Siguiendo" : "Seguir") {
                                Task {
                                    do {
                                        try await store.setFollowing(user, follow:!user.following)
                                        await searchNow()
                                    }
                                    catch {
                                        status = PawlyServiceMessage.key(for: error)
                                    }
                                }
                            }.buttonStyle(.borderedProminent).tint(PawlyColors.accentFill)
                            Button("Mensaje") {
                                Task { do {
                                    _ = try await store.startConversation(username: user.username)
                                    status = "Conversación creada. Ya aparece en la pestaña Mensajes."
                                } catch {
                                    status = PawlyServiceMessage.key(for: error)
                                }}
                            }.buttonStyle(.bordered)
                            Menu {
                                Button(role: .destructive) { blockCandidate = user } label: { Label(
                                    "Bloquear",
                                    systemImage: "hand.raised"
                                ) }
                                Button { reportCandidate = user } label: { Label("Denunciar", systemImage: "flag") }
                            } label: { Label("ax.personActions", systemImage: "ellipsis").labelStyle(.iconOnly).frame(
                                minWidth: 44,
                                minHeight: 44
                            ) }.accessibilityValue(Text(verbatim: user.displayName))
                        }
                    }.padding(.vertical, 5)
                }
            }
            .navigationTitle("Personas Pawly")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() }}}
            .confirmationDialog(
                "¿Bloquear a @\(blockCandidate?.username ?? "")?",
                isPresented: Binding(get: { blockCandidate != nil }, set: { if !$0 { blockCandidate = nil }}),
                titleVisibility: .visible
            ) {
                Button("Bloquear", role: .destructive) {
                    if let user = blockCandidate { Task { do {
                        try await store.blockUser(user)
                        results.removeAll { $0.id == user.id }
                        status = "Cuenta bloqueada."
                    } catch {
                        status = PawlyServiceMessage.key(for: error)
                    }}}
                    blockCandidate = nil
                }
            }
            .confirmationDialog(
                "Motivo de la denuncia",
                isPresented: Binding(get: { reportCandidate != nil }, set: { if !$0 { reportCandidate = nil }}),
                titleVisibility: .visible
            ) {
                ForEach(
                    ["Acoso o comportamiento abusivo", "Spam o publicidad", "Contenido inapropiado",
                     "Suplantación de identidad"],
                    id: \.self
                ) { reason in
                    Button(LocalizedStringKey(reason)) {
                        if let user = reportCandidate { Task { do {
                            try await store.reportUser(
                                user,
                                reason: reason
                            )
                            status = "Denuncia enviada para revisión."
                        } catch {
                            status = PawlyServiceMessage.key(for: error)
                        }}
                        }
                        reportCandidate = nil
                    }
                }
            }
        }
    }
    private func search() { Task {
        await searchNow()
    }}
    @MainActor private func searchNow() async {
        loading = true
        do {
            results = try await store
                .searchUsers(query.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "@")))
            status = results.isEmpty ? "No se han encontrado perfiles públicos." : nil
        }
        catch {
            status = PawlyServiceMessage.key(for: error)
        }
        loading = false
    }
}
