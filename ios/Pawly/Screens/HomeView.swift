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
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let pet = pets.selectedPet {
                        PawlyHomeCareSection(pet: pet).id(pet)
                    } else {
                        PawlyEmptyState(
                            icon: "pawprint",
                            title: "Tu historia empieza aquí",
                            detail: "Añade el perfil de tu mascota para organizar sus cuidados y recuerdos."
                        )
                        .frame(minHeight: 230)
                    }

                    if let error = pets.errorMessage {
                        Text(LocalizedStringKey(error))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(PawlyColors.canvas)
            .navigationBarHidden(true)
            .refreshable { await pets.loadPets() }
        }
    }
}
