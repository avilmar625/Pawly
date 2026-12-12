import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PostComposerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var petID = ""
    @State private var pickPoint = false
    @State private var link: URL?
    @State private var tagged: PawlyIdentity?
    @State private var tagPicker = false
    @StateObject private var clip = PawlyAttachmentDraft(maximumDuration: 60)
    var initialCategory: String = "STORY"
    @State private var song: PawlySong?
    @State private var choosingSong = false
    private var publicationText: String {
        [text, song?.lines ?? "", link?.absoluteString ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    var onPublish: (String, String, String, String, String, String?) async throws -> Void
    @State private var text = ""
    @State private var category = "STORY"
    @State private var busy = false
    @State private var error: String?
    @StateObject private var attachment = PawlyAttachmentDraft()
    var body: some View {
        NavigationStack {
            Form {
                Picker("Tipo", selection: $category) { Text("Historia").tag("STORY")
                    Text("Adopción").tag("ADOPTION")
                    Text("Perdido").tag("LOST")
                    Text("Encontrado").tag("FOUND")
                    Text("Acogida").tag("FOSTER")
                }
                TextField("¿Qué queréis compartir?", text: $text, axis: .vertical).lineLimit(5 ... 10)
                Section("Archivo adjunto") {
                    #if DEBUG && targetEnvironment(simulator)
                        if PawlyApp.usesFixtureFiles {
                            Button {
                                let data = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40))
                                    .pngData { context in
                                        UIColor.green.setFill()
                                        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
                                    }
                                attachment.capture(data, kind: .photo)
                            } label: { Text(verbatim: "Fixture") }.accessibilityIdentifier("post.fixturePhoto")
                        }
                    #endif
                    PawlyMediaActions { PawlyDraftButtons(draft: attachment, video: false)
                        PawlyDraftButtons(draft: clip, video: true)
                    }
                    PawlyDraftPreview(draft: attachment)
                    PawlyDraftPreview(draft: clip)
                }
                Section {
                    Button { choosingSong = true } label: { Label("Música", systemImage: "music.note") }
                    if let song {
                        PawlySongCard(song: song)
                        Button("Quitar", role: .destructive) { self.song = nil }
                    }
                }.sheet(isPresented: $choosingSong) { PawlySongSearch { song = $0
                    choosingSong = false
                } }
                Picker("Mascota", selection: $petID) {
                    Text("Sin mascota").tag("")
                    ForEach(pets.pets) { pet in Text(verbatim: pet.name).tag(pet.id) }
                }
                Button { pickPoint = true } label: { Label("Ubicación", systemImage: "map") }
                if let link { HStack { Link("Ver detalle", destination: link)
                    Spacer()
                    Button("Quitar") { self.link = nil }
                } }
                if Auth.auth().currentUser?.isEmailVerified == true {
                    Button { tagPicker = true } label: { Label("Mencionar", systemImage: "at") }
                    if let tagged { HStack { PawlyIdentityRow(person: tagged)
                        Spacer()
                        Button("Quitar") { self.tagged = nil }
                    } }
                }
                if busy { ProgressView("Publicando…") }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
            }
            .disabled(busy)
            .sheet(isPresented: $pickPoint) {
                PawlyMapPointPicker(query: "", point: nil, title: "Ubicación") { name, point in
                    link = PawlyMapPoint.shareURL(
                        point,
                        name: name
                    )
                }
            }
            .sheet(isPresented: $tagPicker) {
                NavigationStack { List { PawlyRecipientPicker { person in tagged = person
                    tagPicker = false
                } }
                .navigationTitle("Mencionar").toolbar { Button("Cerrar") { tagPicker = false } }
                }
            }
            .interactiveDismissDisabled(busy)
            .navigationTitle("Nueva publicación").onAppear { category = initialCategory }.toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button(busy ? "Publicando…" : "Publicar") {
                    Task {
                        busy = true
                        do {
                            guard let uid = Auth.auth().currentUser?.uid else { throw PawlyCommunityError.notSignedIn }
                            let media = try await attachment.upload(owner: uid, forPost: true)
                            let video = try await clip.upload(owner: uid, forPost: true)
                            let body = publicationText
                            try await onPublish(
                                body,
                                pets.pets.first(where: { $0.id == petID })?.name ?? "",
                                category,
                                media.image,
                                video.video,
                                tagged?.id
                            )
                            dismiss()
                        } catch {
                            self.error = PawlyServiceMessage.key(for: error)
                        }
                        busy = false
                    }
                }
                .disabled(busy || clip.loading || attachment.loading || publicationText
                    .count > 2000 ||
                    (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !attachment.hasAttachment && !clip
                        .hasAttachment && link == nil && song == nil))
                }
            }
        }
    }
}
