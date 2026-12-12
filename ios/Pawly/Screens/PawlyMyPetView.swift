import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlyMyPetView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let sections = ["Hoy", "Salud", "Diario", "Agenda", "Galería"]
    @EnvironmentObject private var pets: PawlyPetStore
    @SceneStorage("pawly.myPet.section") private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 9) {
                if section != 3 || typeSize.isAccessibilitySize { PawlyPetHeader() }
                if typeSize.isAccessibilitySize {
                    Menu {
                        ForEach(sections.indices, id: \.self) { index in
                            Button { section = index } label: {
                                if section == index { Label(
                                    LocalizedStringKey(sections[index]),
                                    systemImage: "checkmark"
                                ) }
                                else { Text(LocalizedStringKey(sections[index])) }
                            }.accessibilityIdentifier("pet.section." + String(index))
                        }
                    } label: {
                        Label(LocalizedStringKey(sections[section]), systemImage: "list.bullet")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.accessibilityHint("ax.pet.sections").accessibilityIdentifier("pet.sections.menu")
                } else {
                    HStack(spacing: 4) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { index, label in
                            Button { section = index } label: {
                                Text(LocalizedStringKey(label))
                                    .font(.subheadline.weight(section == index ? .semibold : .regular))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                                    .foregroundStyle(section == index ? PawlyColors.primary : PawlyColors.ink)
                                    .background(
                                        section == index ? PawlyColors.mint : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 12)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pet.section." + String(index))
                            .accessibilityAddTraits(section == index ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(PawlyColors.surface)
            Divider()
            switch section {
            case 1: CareView().id(pets.selectedPetID)
            case 2: DiaryView().id(pets.selectedPetID)
            case 3:
                NavigationStack {
                    PawlyCalendarView()
                        .id(pets.selectedPetID)
                        .toolbar {
                            ToolbarItem(placement: .principal) { if !typeSize.isAccessibilitySize { PawlyPetHeader() } }
                        }
                }
            case 4:
                NavigationStack {
                    if let pet = pets.selectedPet { PawlyPetGallery(pet: pet).id(pet) }
                    else { PawlyEmptyState(
                        icon: "pawprint",
                        title: "Selecciona una mascota",
                        detail: "Añade una mascota"
                    ) }
                }
            default: HomeView()
            }
        }
        .background(PawlyColors.canvas)
    }
}
