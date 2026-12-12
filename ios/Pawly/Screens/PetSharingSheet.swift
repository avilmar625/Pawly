import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PetSharingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var username = ""
    @State private var role = "editor"
    @State private var pending: [PawlyPetInvitation] = []
    @State private var status: String?
    @State private var busy = false
    @State private var loading = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Compartir mascotas") {
                    LabeledContent("Mascota") { PetPicker().disabled(busy) }
                    TextField("Nombre de usuario", text: $username).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Permisos", selection: $role) { Text("Puede editar").tag("editor")
                        Text("Solo lectura").tag("reader")
                    }
                    Button(busy ? "Enviando…" : "Enviar invitación") { Task {
                        await invite()
                    }}
                    .disabled(busy || pets.selectedPet == nil || pets.selectedPet?.ownerUID != nil || username
                        .trimmingCharacters(in: .whitespaces).count < 3)
                }
                PawlyRecipientPicker(includeChats: true, requireUsername: true) { person in username = person.username }
                Section("Invitaciones recibidas") {
                    if loading { ProgressView() }
                    else if pending
                        .isEmpty && status ==
                        nil { Text("No tienes invitaciones pendientes.").font(.caption).foregroundStyle(.secondary) }
                    ForEach(pending) { invitation in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(invitation.ownerName) quiere compartir «\(invitation.petName)» contigo.")
                            Text(invitation.role == "reader" ? "Acceso de solo lectura" : "Acceso de edición")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Aceptar") { respond(invitation, true) }.buttonStyle(.borderedProminent)
                                    .tint(PawlyColors.accentFill)
                                Button("Rechazar", role: .destructive) { respond(invitation, false) }
                                    .buttonStyle(.bordered)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                if let status {
                    Section { Text(LocalizedStringKey(status)).font(.footnote).foregroundStyle(PawlyColors.muted) }
                }
            }
            .navigationTitle("Compartir mascotas")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() }}}
            .task { await load() }
        }
    }
    @MainActor private func load() async {
        loading = true
        defer { loading = false }
        do {
            pending = try await pets.pendingInvitations()
        } catch {
            status = PawlyServiceMessage.key(for: error)
        }
    }
    @MainActor private func invite() async {
        guard let pet = pets.selectedPet else { return }
        busy = true
        do {
            try await pets.invite(username, role: role, pet: pet)
            username = ""
            status = "Invitación enviada."
        }
        catch {
            status = PawlyServiceMessage.key(for: error)
        }
        busy = false
    }
    private func respond(_ invitation: PawlyPetInvitation, _ accept: Bool) {
        Task {
            do {
                try await pets.respondToInvitation(invitation, accept: accept)
                await pets.loadPets()
                pending.removeAll { $0.id == invitation.id }
                status = accept ? "Perfil compartido añadido a tu cuenta." : "Invitación rechazada."
            }
            catch {
                status = PawlyServiceMessage.key(for: error)
            }
        }
    }
}
