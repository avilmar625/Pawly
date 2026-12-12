import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct HomeView: View {
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var adding = false
    var body: some View {
        NavigationStack {
            Group {
                if let pet = pets.selectedPet {
                    PawlyHomeCareSection(pet: pet).id(pet)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if pets.isLoading {
                                ProgressView().frame(maxWidth: .infinity)
                            } else if pets.errorMessage == nil {
                                PawlyEmptyState(
                                    icon: "pawprint",
                                    title: "Tu historia empieza aquí",
                                    detail: "Añade el perfil de tu mascota para organizar sus cuidados y recuerdos."
                                )
                                .frame(minHeight: 160)
                                Button { adding = true } label: {
                                    Label("Añadir mascota", systemImage: "plus.circle.fill")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(PawlyColors.accentFill)
                                .accessibilityIdentifier("onboarding.addPet")
                            }

                            PawlyPetLoadNotice()
                        }
                        .padding(18)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("home.scroll")
                }
            }
            .background(PawlyColors.canvas)
            .navigationBarHidden(true)
            .sheet(isPresented: $adding) { PetFormSheet() }
            .refreshable { await pets.loadPets() }
        }
    }
}

struct PawlyPetLoadNotice: View {
    @EnvironmentObject private var pets: PawlyPetStore
    var body: some View {
        if let error = pets.errorMessage {
            Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(PawlyColors.ink)
            Button("Reintentar") { Task {
                await pets.loadPets()
            } }
        }
    }
}
