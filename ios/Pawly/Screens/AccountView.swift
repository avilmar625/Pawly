import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct AccountView: View {
    @EnvironmentObject private var session: PawlySession
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var error: String?
    @State private var deletionStatus: String?
    @State private var showDeletionConfirmation = false
    @State private var deletionBusy = false
    @State private var deletionListener: ListenerRegistration?
    var body: some View {
        NavigationStack {
            Form {
                Section("Cuenta") {
                    LabeledContent("Correo", value: session.user?.email ?? "—")
                    LabeledContent(
                        "Verificación",
                        value: session.user?.isEmailVerified == true ? "Verificado" : "Pendiente"
                    )
                    NavigationLink { PawlyProfileEditorView() } label: { Label(
                        "Editar perfil público",
                        systemImage: "person.crop.circle"
                    ) }
                }
                Section("Mascotas") {
                    ForEach(pets.pets) { pet in Text(pet.name) }
                    NavigationLink { PetSharingSheet() } label: { Label(
                        "Compartir una mascota",
                        systemImage: "person.2.badge.plus"
                    ) }
                }
                Section("Privacidad") {
                    Button("Solicitar eliminación de cuenta", role: .destructive) { showDeletionConfirmation = true }
                        .disabled(deletionBusy || deletionStatus != nil)
                    if let deletionStatus {
                        Text(LocalizedStringKey(deletionStatus)).font(.footnote).foregroundStyle(PawlyColors.muted)
                        Text("deletion.estimate").font(.footnote).foregroundStyle(PawlyColors.muted)
                    }
                }
                Section {
                    Button("Cerrar sesión", role: .destructive) {
                        do {
                            try session.signOut()
                        } catch {
                            self.error = PawlyServiceMessage.key(for: error)
                        }
                    }
                }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
            }
            .navigationTitle("Mi cuenta")
            .confirmationDialog(
                "¿Solicitar la eliminación de tu cuenta?",
                isPresented: $showDeletionConfirmation,
                titleVisibility: .visible
            ) {
                Button("Enviar solicitud", role: .destructive) {
                    deletionBusy = true
                    Task { defer { deletionBusy = false }
                        do {
                            try await session.requestAccountDeletion()
                            deletionStatus = "deletion.queued"
                            error = nil
                        } catch {
                            self.error = PawlyServiceMessage.key(for: error)
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("deletion.confirm") }
            .onAppear {
                guard let uid = session.user?.uid else { return }
                deletionListener?.remove()
                deletionListener = Firestore.firestore().collection("accountDeletionJobs").document(uid)
                    .addSnapshotListener { snapshot, _ in
                        guard let snapshot, !snapshot.metadata.hasPendingWrites else { return }
                        deletionStatus = (snapshot.get("status") as? String).map { "deletion." + $0 }
                    }
            }
            .onDisappear { deletionListener?.remove()
                deletionListener = nil
            }
        }
    }
}
