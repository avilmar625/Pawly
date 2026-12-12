import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PetFormSheet: View {
    @EnvironmentObject private var pets: PawlyPetStore
    @Environment(\.dismiss) private var dismiss
    let pet: PawlyPet?
    @State private var name = ""
    @State private var breed = ""
    @State private var age = ""
    @State private var species = "Perro"
    @State private var description = ""
    @State private var photoURL = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var error: String?
    @State private var saving = false
    init(pet: PawlyPet? = nil) {
        self.pet = pet
        _name = State(initialValue: pet?.name ?? "")
        _breed = State(initialValue: pet?.breed ?? "")
        _age = State(initialValue: pet?.age ?? "")
        _species = State(initialValue: pet?.species ?? "Perro")
        _description = State(initialValue: pet?.description ?? "")
        _photoURL = State(initialValue: pet?.photoURL ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Tu compañero") {
                    TextField("Nombre", text: $name)
                    TextField("Raza", text: $breed)
                    TextField("Edad", text: $age)
                    Picker("Especie", selection: $species) { ForEach(
                        ["Perro", "Gato", "Conejo", "Ave", "Roedor", "Reptil", "Otro"],
                        id: \.self
                    ) { Text(LocalizedStringKey($0)) }}
                    TextField("Descripción", text: $description, axis: .vertical).lineLimit(2 ... 4)
                }
                Section("Fotografía") {
                    PhotosPicker(selection: $photoItem, matching: .images) { Label(
                        "Elegir de la galería",
                        systemImage: "photo"
                    ) }
                    PawlyCameraButton { data in photoItem = nil
                        photoData = data
                    }
                    if let data = photoData,
                       let image = UIImage(data: data)
                    {
                        Image(uiImage: image).resizable().scaledToFill().frame(height: 150).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    else if let url = URL(string: photoURL),!photoURL.isEmpty {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            ProgressView()
                        }
                        .frame(height: 150).clipped().clipShape(RoundedRectangle(cornerRadius: 14)).pawlyPhoto(url)
                    }
                }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
            }
            .navigationTitle(pet == nil ? "Añadir mascota" : "Editar mascota")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }}
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Guardando…" : "Guardar") {
                        Task {
                            saving = true
                            do {
                                var finalURL = photoURL
                                if let data = photoData, let uid = Auth.auth().currentUser?.uid {
                                    finalURL = try await PawlyCloudinaryUploader().uploadImage(
                                        data,
                                        folder: "dog-photos",
                                        ownerUID: uid
                                    )
                                }
                                if let pet {
                                    try await pets.updatePet(
                                        pet,
                                        name: name,
                                        breed: breed,
                                        age: age,
                                        species: species,
                                        description: description,
                                        photoURL: finalURL
                                    )
                                } else {
                                    try await pets.savePet(
                                        name: name,
                                        breed: breed,
                                        age: age,
                                        species: species,
                                        description: description,
                                        photoURL: finalURL
                                    )
                                }
                                dismiss()
                            } catch {
                                self.error = PawlyServiceMessage.key(for: error)
                            }
                            saving = false
                        }
                    }.disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                Task {
                    do {
                        photoData = try await item.loadTransferable(type: Data.self)
                    } catch {
                        self.error = PawlyServiceMessage.key(for: error)
                    }
                }
            }
        }
    }
}
