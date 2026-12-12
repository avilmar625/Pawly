import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PetPicker: View {
    @EnvironmentObject private var pets: PawlyPetStore
    var body: some View {
        Menu {
            ForEach(pets.pets) { pet in
                Button { pets.select(pet) } label: {
                    if pet.id == pets.selectedPetID { Label(
                        pet.name,
                        systemImage: pet.ownerUID == nil ? "checkmark" : "person.2.fill"
                    ) } else { Text(pet.ownerUID == nil ? pet.name : "\(pet.name) · Compartida") }
                }
            }
        } label: {
            HStack(spacing: 6) { Text(pets.selectedPet?.name ?? "Elige mascota")
                Image(systemName: "chevron.down").font(.caption)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(PawlyColors.primary)
            .padding(.horizontal, 12).padding(.vertical, 8).background(PawlyColors.mint, in: Capsule())
        }
        .accessibilityLabel("Cambiar de mascota")
        .accessibilityValue(Text(verbatim: pets.selectedPet?.name ?? ""))
    }
}
