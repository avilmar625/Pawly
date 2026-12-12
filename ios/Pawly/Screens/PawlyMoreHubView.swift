import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyMoreHubView: View {
    @EnvironmentObject private var session: PawlySession
    private var preferenceScope: String { Auth.auth().currentUser?.uid ?? "guest" }
    private func sectionKey(_ name: String) -> String { "pawly.more.\(preferenceScope).\(name)" }

    var body: some View {
        NavigationStack {
            List {
                HStack(spacing: 12) {
                    PawlyAvatarPlaceholder().frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tu espacio Pawly").font(.headline).foregroundStyle(PawlyColors.ink)
                        Text(session.user?.displayName ?? session.user?
                            .email ?? "Tu compañero y todos vuestros recursos")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                Section {
                    PawlyPersistentDisclosureGroup(
                        title: "Tu día a día", subtitle: "Diario, agenda, eventos y recursos", icon: "pawprint.fill",
                        indent: 12, storageKey: sectionKey("daily"), defaultExpanded: true
                    ) {
                        NavigationLink { PawlyLearningHubView() } label: { Label(
                            "Aprender y descubrir",
                            systemImage: "graduationcap.fill"
                        ) }
                        NavigationLink { PawlyEventsView() } label: { Label(
                            "Eventos y quedadas",
                            systemImage: "calendar.badge.plus"
                        ) }
                        NavigationLink { PawlyExpensesView() } label: { Label(
                            "Gastos de mi mascota",
                            systemImage: "receipt"
                        ) }
                        NavigationLink { PawlyProfessionalDirectoryView() } label: { Label(
                            "Profesionales",
                            systemImage: "stethoscope"
                        ) }
                        NavigationLink { PawlyMarketView() } label: { Label("Pawly Market", systemImage: "bag.fill") }
                    }.padding(.vertical, 3).id(sectionKey("daily"))
                }
                Section {
                    PawlyPersistentDisclosureGroup(
                        title: "Personas y mascotas", subtitle: "Perfiles, compartición y privacidad",
                        icon: "person.2.fill",
                        indent: 12, storageKey: sectionKey("people"), headerIdentifier: "more.people",
                        defaultExpanded: false
                    ) {
                        NavigationLink { PawlyProfileEditorView() } label: { Label(
                            "Mi perfil público",
                            systemImage: "person.crop.circle"
                        ) }
                        if let id = session.user?.uid {
                            NavigationLink { PawlyProfileShareView(profileID: id) } label: { Label(
                                "Compartir perfil",
                                systemImage: "square.and.arrow.up"
                            ) }
                        }
                        NavigationLink { PetSharingSheet() } label: { Label(
                            "Compartir mascotas",
                            systemImage: "person.2.badge.plus"
                        ) }
                        NavigationLink { AccountView() } label: { Label(
                            "Cuenta y privacidad",
                            systemImage: "person.badge.key.fill"
                        ) }
                        NavigationLink { PawlyBlockedUsersView() } label: { Label(
                            "Usuarios bloqueados",
                            systemImage: "hand.raised"
                        ) }
                        NavigationLink { PawlyBackupView() } label: { Label(
                            "Copias de seguridad",
                            systemImage: "externaldrive"
                        ) }
                        NavigationLink { PawlyLostPetView() } label: {
                            Label("He perdido mi mascota", systemImage: "pawprint.fill").font(.headline)
                                .foregroundStyle(.orange)
                        }.accessibilityIdentifier("more.lostPet")
                    }.padding(.vertical, 3).id(sectionKey("people"))
                }
                Section {
                    PawlyPersistentDisclosureGroup(
                        title: "Aplicación", subtitle: "Apariencia, información y administración",
                        icon: "slider.horizontal.3",
                        indent: 12, storageKey: sectionKey("app"), defaultExpanded: false
                    ) {
                        NavigationLink { PawlySettingsView() } label: { Label(
                            "Ajustes y apariencia",
                            systemImage: "slider.horizontal.3"
                        ) }
                        NavigationLink { PawlyAboutView() } label: { Label("Acerca de Pawly", systemImage: "pawprint") }
                        NavigationLink { PawlyModerationView() } label: { Label(
                            "Centro de moderación",
                            systemImage: "shield.lefthalf.filled"
                        ) }
                    }.padding(.vertical, 3).id(sectionKey("app"))
                }
                Section {
                    Button(role: .destructive) { try? session.signOut() } label: { Label(
                        "Cerrar sesión",
                        systemImage: "rectangle.portrait.and.arrow.right"
                    ) }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Más")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
