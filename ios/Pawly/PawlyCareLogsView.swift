import SwiftUI
import PhotosUI
import FirebaseAuth

struct PawlyCareLogsView: View {
    init(startWithForm: Bool = false) { _showAdd = State(initialValue: startWithForm) }
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var cursor: PawlyPetStore.CareCursor?
    @State private var request = UUID()
    @State private var displayedPet: PawlyPet?
    @State private var logs: [PawlyCareLogEntry] = []
    @State private var showAdd = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Group {
            if let pet = pets.selectedPet {
                List {
                    if logs.isEmpty && !busy && error == nil {
                        PawlyEmptyState(
                            icon: "checklist",
                            title: "Aún no hay acciones registradas",
                            detail: "Anota paseos, comidas, medicación, higiene y otros cuidados."
                        )
                    }
                    ForEach(logs) { entry in
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .top) {
                                Image(systemName: icon(for: entry.action))
                                    .font(.title3)
                                    .foregroundStyle(PawlyColors.primary)
                                    .frame(width: 40, height: 40)
                                    .background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.taskTitle).font(.headline)
                                    Text("\(entry.action) · \(entry.actorName)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let date = entry.occurredAt {
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            if !entry.note.isEmpty { Text(entry.note).font(.subheadline) }
                            if !entry.description
                                .isEmpty { Text(entry.description).font(.caption).foregroundStyle(.secondary) }
                            if !entry.walker
                                .isEmpty
                            {
                                Label(entry.walker, systemImage: "figure.walk").font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let distance = entry.distanceKm {
                                Label(
                                    String(format: "%.2f km", distance),
                                    systemImage: "point.topleft.down.to.point.bottomright.curvepath"
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            if !entry.mapURL.isEmpty, let url = URL(string: entry.mapURL) {
                                Link(destination: url) { Label("Ver mapa", systemImage: "map").font(.caption) }
                            }
                            PawlyDiaryGallery(
                                photos: entry.photoURLs,
                                videos: entry.videoURL.isEmpty ? [] : [entry.videoURL]
                            )
                        }
                        .padding(.vertical, 5)
                    }
                    if busy { ProgressView() }
                    else if let error {
                        Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red)
                        Button("Reintentar") { Task {
                            await load(pet, more: cursor != nil)
                        } }
                    } else if cursor != nil {
                        Button("Cargar más") { Task {
                            await load(pet, more: true)
                        } }
                    }
                }
                .navigationTitle("Historial de cuidados")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { PetPicker() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showAdd = true } label: {
                            Label("Añadir registro", systemImage: "plus.circle.fill").labelStyle(.iconOnly)
                        }
                        .disabled(busy)
                    }
                }
                .refreshable { await load(pet) }
                .task(id: pet) { await load(pet) }
                .sheet(isPresented: $showAdd) {
                    PawlyCareLogForm(pet: pet) { _, _ in
                        await load(pet)
                    }
                }
            } else {
                PawlyEmptyState(
                    icon: "pawprint",
                    title: "Selecciona una mascota",
                    detail: "El historial registra las acciones realizadas para cada mascota."
                )
            }
        }
    }

    @MainActor private func load(_ pet: PawlyPet, more: Bool = false) async {
        guard !more || (!busy && cursor != nil) else { return }
        let id = UUID()
        request = id
        if displayedPet != pet { logs = []
            cursor = nil
            displayedPet = pet
        }
        busy = true
        error = nil
        defer { if request == id { busy = false } }
        do {
            let page = try await pets.carePage(pet, after: more ? cursor : nil)
            guard request == id, pets.selectedPet == pet, !Task.isCancelled else { return }
            let previous = more ? logs : []
            let ids = Set(previous.map(\.id))
            logs = previous + page.rows.filter { !ids.contains($0.id) }
            cursor = page.next
        } catch {
            if request == id && !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
        }
    }

    private func icon(for action: String) -> String {
        switch action {
        case "Paseo": return "figure.walk"
        case "Comida": return "fork.knife"
        case "Medicación": return "pills"
        case "Higiene": return "shower"
        default: return "pawprint"
        }
    }
}

struct PawlyCareLogForm: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var chosenID: String
    @StateObject private var video = PawlyAttachmentDraft(maximumDuration: 60)
    @State private var mapOpen = false
    let fixedAction: Bool
    var onSave: (PawlyPet, PawlyCareLogEntry) async -> Void

    @State private var title: String
    @State private var action: String

    init(
        pet: PawlyPet,
        initialAction: String? = nil,
        onSave: @escaping (PawlyPet, PawlyCareLogEntry) async -> Void
    ) {
        _chosenID = State(initialValue: Self.choiceID(pet))
        self.fixedAction = initialAction != nil
        self.onSave = onSave
        _title = State(initialValue: initialAction ?? "Paseo")
        _action = State(initialValue: initialAction ?? "Paseo")
    }
    private static func choiceID(_ pet: PawlyPet) -> String { (pet.ownerUID ?? "") + "/" + pet.id }
    @State private var note = ""
    @State private var distance = ""
    @State private var description = ""
    @State private var walker = ""
    @State private var photos: [PhotosPickerItem] = []
    @State private var cameraPhotos: [Data] = []
    @State private var mapURL = ""
    @State private var busy = false
    @State private var error: String?

    private let actions = ["Paseo", "Comida", "Medicación", "Higiene", "Otro"]

    var body: some View {
        NavigationStack {
            Form {
                Section(action == "Paseo" ? "Vuestro paseo" : "Acción realizada") {
                    if !fixedAction {
                        Picker("Tipo", selection: $action) {
                            ForEach(actions, id: \.self) { Text(LocalizedStringKey($0)) }
                        }.onChange(of: action) { next in if actions.contains(title) { title = next } }
                    }
                    TextField(action == "Paseo" ? "Nombre del paseo" : "Qué se ha hecho", text: $title)
                    TextField(
                        action == "Paseo" ? "Quién ha paseado (opcional)" : "Cuidador o responsable (opcional)",
                        text: $walker
                    )
                }
                if action == "Paseo" {
                    Section("Paseo") {
                        TextField("Distancia en km (opcional)", text: $distance)
                            .keyboardType(.decimalPad)
                        Button { mapOpen = true } label: { Label("Seleccionar zona del paseo", systemImage: "map") }
                        TextField("Enlace HTTPS al mapa (opcional)", text: $mapURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Section("Detalles") {
                    TextField("Notas", text: $note, axis: .vertical).lineLimit(2 ... 5)
                    TextField("Descripción (opcional)", text: $description, axis: .vertical).lineLimit(2 ... 5)
                }
                Section("Archivo adjunto") {
                    PawlyMediaActions {
                        PhotosPicker(
                            selection: $photos,
                            maxSelectionCount: max(1, 4 - cameraPhotos.count),
                            matching: .images
                        ) {
                            Label("Elegir de la galería", systemImage: "photo")
                        }.disabled(cameraPhotos.count >= 4)
                        PawlyCameraButton { data in
                            if photos.count + cameraPhotos.count < 4 { cameraPhotos.append(data) }
                        }
                        .disabled(photos.count + cameraPhotos.count >= 4)
                        if action == "Paseo" { PawlyDraftButtons(draft: video, video: true) }
                    }
                    if action == "Paseo" { PawlyDraftPreview(draft: video) }
                    if photos.count + cameraPhotos.count > 0 {
                        PawlyPhotoSelection(gallery: $photos, camera: $cameraPhotos)
                        LabeledContent("Fotografías seleccionadas", value: "\(photos.count + cameraPhotos.count)/4")
                        Button("Quitar selección", role: .destructive) { photos = []
                            cameraPhotos = []
                        }.buttonStyle(.borderless)
                    }
                }
                Section {
                    Picker("Mascota", selection: $chosenID) {
                        ForEach(pets.pets, id: \.self) { pet in Text(verbatim: pet.name).tag(Self.choiceID(pet)) }
                    }
                    Text("El registro se compartirá con las personas que tengan permiso de edición en esta mascota.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .sheet(isPresented: $mapOpen) {
                PawlyMapPointPicker(
                    query: "",
                    point: URLComponents(string: mapURL)?.queryItems?.first(where: { $0.name == "ll" })?.value
                        .flatMap(PawlyMapPoint.parse),
                    title: "Seleccionar zona del paseo"
                ) { name, point in
                    var url = URLComponents()
                    url.scheme = "https"
                    url.host = "maps.apple.com"
                    url.path = "/"
                    url.queryItems = [
                        URLQueryItem(name: "ll", value: PawlyMapPoint.label(point, approximate: false)),
                        URLQueryItem(name: "q", value: name)
                    ]
                    mapURL = url.url?.absoluteString ?? ""
                }
            }
            .navigationTitle(action == "Paseo" ? "Registrar paseo" : "Registrar cuidado")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Guardando…" : "Guardar") {
                        Task {
                            busy = true
                            defer { busy = false }
                            let raw = distance.trimmingCharacters(in: .whitespacesAndNewlines)
                                .replacingOccurrences(of: ",", with: ".")
                            let parsedDistance = raw.isEmpty ? nil : Double(raw)
                            if !raw
                                .isEmpty &&
                                (parsedDistance == nil || parsedDistance! < 0.01 || parsedDistance! > 1000)
                            {
                                error = "La distancia debe estar entre 0,01 y 1000 km."
                                return
                            }
                            let cleanMap = action == "Paseo" ? mapURL
                                .trimmingCharacters(in: .whitespacesAndNewlines) : ""
                            if !cleanMap
                                .isEmpty &&
                                (URL(string: cleanMap)?.scheme?.lowercased() != "https" || URL(string: cleanMap)?
                                    .host == nil)
                            {
                                error = "Introduce un enlace válido que comience por https://."
                                return
                            }
                            do {
                                var imageData = cameraPhotos
                                for item in photos {
                                    guard let data = try await item.loadTransferable(type: Data.self)
                                    else { throw PawlyMediaError.invalidImage }
                                    imageData.append(data)
                                }
                                guard let selected = pets.pets.first(where: { Self.choiceID($0) == chosenID }),
                                      let uid = Auth.auth().currentUser?.uid else { throw PawlyStoreError.notSignedIn }
                                let clip = action == "Paseo" ? try await video.upload(owner: uid, prefix: "pet")
                                    .video : ""
                                var urls: [String] = []
                                for bytes in imageData.prefix(4) {
                                    urls.append(try await PawlyCloudinaryUploader().uploadImage(
                                        bytes,
                                        folder: "pet-photos",
                                        ownerUID: uid
                                    ))
                                }
                                guard Auth.auth().currentUser?.uid == uid else { throw PawlyStoreError.notSignedIn }
                                let saved = try await pets.logCareAction(
                                    pet: selected,
                                    taskTitle: title,
                                    action: action,
                                    note: note,
                                    distanceKm: parsedDistance,
                                    description: description,
                                    walker: walker,
                                    photoURLs: urls,
                                    mapURL: cleanMap,
                                    videoURL: clip
                                )
                                await onSave(selected, saved)
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                        }
                    }
                    .disabled(busy || video.loading || video.error != nil || title
                        .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
