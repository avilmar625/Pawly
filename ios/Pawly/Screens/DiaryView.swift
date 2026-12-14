import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

private enum DiaryDraftAttachment: Equatable {
    case photo(PhotosPickerItem), camera(Data), video(PhotosPickerItem), recording(URL)
}

struct DiaryView: View {
    @State private var attachmentOrder: [DiaryDraftAttachment] = []
    private var attachments: [DiaryDraftAttachment] {
        selectedPhotos.map(DiaryDraftAttachment.photo) + cameraPhotos.map(DiaryDraftAttachment.camera)
            + pickedClips.map(DiaryDraftAttachment.video) + recordedClips.map { .recording($0.url) }
    }

    enum HomeSheet: String, Identifiable {
        case photo, anniversary
        var id: String { rawValue }
    }

    private let homeSheet: HomeSheet?

    init(homeSheet: HomeSheet? = nil) {
        self.homeSheet = homeSheet
    }

    @Environment(\.dismiss) private var dismiss
    @State private var promptedForPhoto = false
    @State private var saveFailure: String?
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var cursor: PawlyPetStore.DiaryCursor?
    @State private var loadingPage = false
    @State private var pageRequest = UUID()
    @State private var entries: [PawlyDiaryEntry] = []
    @State private var title = ""
    @State private var note = ""
    @State private var category = "Paseos"
    @State private var date = Date()
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var cameraPhotos: [Data] = []
    @State private var editorExpanded = false
    @State private var showPhotoSources = false
    @State private var launchCamera = false
    @State private var showPhotoPicker = false
    @State private var diaryFilter = "Todos"
    @State private var pickedClips: [PhotosPickerItem] = []
    @State private var recordedClips: [PawlyRecordedClip] = []
    @State private var searchOpen = false
    @State private var search = ""
    @State private var newestFirst = true
    @State private var draftID = UUID()
    @State private var saveTask: Task<Void, Never>?
    @State private var deadline: Task<Void, Never>?
    @State private var saveStage = "Guardando…"
    @State private var currentTransfer: UUID?
    @State private var sentPercent: Int?
    private var busy: Bool { saveTask != nil }
    @State private var error: String?

    private var preferenceScope: String {
        "\(Auth.auth().currentUser?.uid ?? "guest").\(pets.selectedPetID ?? "no-pet")"
    }
    private var editorStorageKey: String { "pawly.diary.\(preferenceScope).newMemory" }
    private var diaryCategories: [String] { ["Todos"] + Set(entries.map(\.category)).sorted() }
    private var needsCompleteDiary: Bool {
        searchOpen || diaryFilter != "Todos" || !newestFirst
    }

    private var filteredEntries: [PawlyDiaryEntry] {
        let matching = entries
            .filter { entry in (diaryFilter == "Todos" || entry.category == diaryFilter) && (search.isEmpty || [
                entry.title,
                entry.text,
                entry.category
            ].contains { $0.localizedStandardContains(search) }) }
        return matching.sorted {
            let left = $0.date ?? $0.updatedAt ?? .distantPast
            let right = $1.date ?? $1.updatedAt ?? .distantPast
            return newestFirst ? left > right : left < right
        }
    }

    @State private var highlightedID: String?
    private var highlighted: PawlyDiaryEntry? {
        filteredEntries.first { $0.id == highlightedID } ?? filteredEntries.first
    }
    private func memory(_ entry: PawlyDiaryEntry, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title.isEmpty ? "Un recuerdo especial" : entry.title)
                        .font(.headline)
                    Text(
                        "\(Text(LocalizedStringKey(entry.category))) · \(entry.date ?? entry.updatedAt ?? Date(), format: .dateTime.day().month(.abbreviated).year())"
                    )
                    .font(.caption).foregroundStyle(PawlyColors.primary)
                }
                Spacer()
                Image(systemName: "pawprint.fill").foregroundStyle(PawlyColors.primary)
                    .padding(9).background(PawlyColors.mint, in: Circle())
            }
            if !compact {
                if !entry.text
                    .isEmpty
                {
                    Text(entry.text).font(.subheadline).foregroundStyle(PawlyColors.ink)
                }
                PawlyDiaryGallery(
                    photos: entry.photos,
                    videos: entry.videoURLs,
                    order: entry.mediaOrder
                )

            }
        }
        .padding(.vertical, 5)
    }

    var body: some View {
        NavigationStack {
            Group {
                if pets.pets.isEmpty {
                    PawlyEmptyState(
                        icon: "book.closed",
                        title: "Tu diario empieza aquí",
                        detail: "Añade una mascota para guardar recuerdos."
                    )
                } else {
                    PawlyListDetail(identifier: "diary") { wide in
                        let activeID = wide ? highlighted?.id : nil
                        List {
                            Section {
                                Button {
                                    editorExpanded.toggle()
                                    if homeSheet == nil {
                                        UserDefaults.standard.set(editorExpanded, forKey: editorStorageKey)
                                    }
                                } label: {
                                    HStack {
                                        Label("Un recuerdo nuevo", systemImage: "book.closed.fill")
                                        Spacer()
                                        Image(systemName: editorExpanded ? "chevron.up" : "chevron.down")
                                    }
                                }.buttonStyle(.borderless)
                                if editorExpanded {
                                    TextField("Título del recuerdo", text: $title)
                                        .textInputAutocapitalization(.sentences).textFieldStyle(.roundedBorder)
                                    TextField(
                                        "Cuenta qué habéis hecho y qué lo hizo especial…",
                                        text: $note,
                                        axis: .vertical
                                    )
                                    .lineLimit(3 ... 7).textFieldStyle(.roundedBorder)
                                    Picker("Categoría", selection: $category) {
                                        ForEach(
                                            ["Paseos", "Viajes", "Juegos", "Amigos", "Celebraciones", "Otros"],
                                            id: \.self
                                        ) { Text(LocalizedStringKey($0)) }
                                    }
                                    .pickerStyle(.menu).buttonStyle(.borderless)
                                    DatePicker("Fecha del recuerdo", selection: $date, displayedComponents: .date)
                                    PawlyMediaActions {
                                        PhotosPicker(
                                            selection: $selectedPhotos,
                                            maxSelectionCount: max(1, 8 - cameraPhotos.count),
                                            selectionBehavior: .ordered,
                                            matching: .images
                                        ) {
                                            Label("Elegir de la galería", systemImage: "photo")
                                        }.buttonStyle(.borderless).disabled(cameraPhotos.count >= 8)
                                        PawlyCameraButton(requestCapture: $launchCamera) { data in
                                            if selectedPhotos.count + cameraPhotos
                                                .count < 8 { cameraPhotos.append(data) }
                                        }
                                        .disabled(selectedPhotos.count + cameraPhotos.count >= 8)
                                        PhotosPicker(
                                            selection: $pickedClips,
                                            maxSelectionCount: max(1, 8 - recordedClips.count),
                                            selectionBehavior: .ordered,
                                            matching: .videos,
                                            preferredItemEncoding: .current
                                        ) {
                                            Label("Elegir vídeo", systemImage: "film")
                                        }.disabled(recordedClips.count >= 8)
                                        PawlyCameraButton(kind: .video, label: "Grabar vídeo") { data in
                                            guard pickedClips.count + recordedClips.count < 8 else { return }
                                            do {
                                                recordedClips.append(try PawlyRecordedClip(data: data))
                                            }
                                            catch {
                                                self.error = PawlyServiceMessage.key(for: error)
                                            }
                                        }.disabled(pickedClips.count + recordedClips.count >= 8)
                                    }.disabled(busy)
                                    if selectedPhotos.count + cameraPhotos.count > 0 {
                                        PawlyPhotoSelection(gallery: $selectedPhotos, camera: $cameraPhotos)
                                        LabeledContent(
                                            "Fotografías seleccionadas",
                                            value: "\(selectedPhotos.count + cameraPhotos.count)/8"
                                        )
                                        Button("Quitar selección", role: .destructive) { selectedPhotos = []
                                            cameraPhotos = []
                                        }.buttonStyle(.borderless)
                                    }

                                    if !pickedClips.isEmpty || !recordedClips.isEmpty {
                                        HStack {
                                            LabeledContent(
                                                "Vídeo",
                                                value: "\(pickedClips.count + recordedClips.count)/8"
                                            )
                                            Button(role: .destructive) { pickedClips = []
                                                recordedClips = []
                                            } label: {
                                                Label("Quitar", systemImage: "trash").labelStyle(.iconOnly)
                                            }
                                        }.disabled(busy)
                                    }

                                }
                            }.disabled(busy)
                            Section {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Button { searchOpen.toggle()
                                            if !searchOpen { search = "" }
                                        } label: { Image(systemName: "magnifyingglass") }
                                            .accessibilityLabel("Buscar").buttonStyle(.borderless)
                                        if searchOpen {
                                            TextField("Buscar", text: $search).textFieldStyle(.roundedBorder)
                                        }
                                        Picker("Filtrar recuerdos", selection: $diaryFilter) {
                                            ForEach(diaryCategories, id: \.self) { Text(LocalizedStringKey($0)).tag($0)
                                            }
                                        }.pickerStyle(.menu).labelsHidden().lineLimit(1)
                                        Spacer(minLength: 2)
                                        Button { newestFirst.toggle() } label: {
                                            Label(
                                                newestFirst ? "Más recientes" : "Más antiguos",
                                                systemImage: newestFirst ? "arrow.down" : "arrow.up"
                                            ).labelStyle(.iconOnly)
                                                .font(.caption.weight(.semibold))
                                        }.buttonStyle(.borderless)
                                    }
                                }
                            }
                            if filteredEntries.isEmpty && !loadingPage && error == nil && cursor == nil {
                                Section {
                                    VStack(spacing: 8) {
                                        Image(systemName: "book.closed.fill").font(.title2)
                                            .foregroundStyle(PawlyColors.primary)
                                        Text(entries
                                            .isEmpty ? "Todavía no hay recuerdos. El primero siempre es especial." :
                                            "No hay recuerdos de esta categoría.")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 18)
                                }
                            } else {
                                Section {
                                    ForEach(filteredEntries) { entry in
                                        Group {
                                            if wide {
                                                Button { highlightedID = entry.id } label: {
                                                    memory(entry, compact: true)
                                                }
                                                .buttonStyle(.borderless)
                                                .accessibilityIdentifier("diary.select." + entry.id)
                                                .accessibilityAddTraits(activeID == entry
                                                    .id ? .isSelected : [])
                                            } else { memory(entry, compact: false) }
                                        }
                                        .listRowBackground(wide && activeID == entry.id ? PawlyColors.mint : nil)
                                        .swipeActions { Button(role: .destructive) { remove(entry) } label: { Label(
                                            "Eliminar",
                                            systemImage: "trash"
                                        ) } }
                                    }
                                }
                            }
                            if loadingPage { ProgressView() }
                            else if let error {
                                Text(LocalizedStringKey(error)).foregroundStyle(.red)
                                Button("Reintentar") { Task {
                                    await load(more: cursor != nil)
                                } }
                            } else if cursor != nil {
                                Button("Cargar más") { Task {
                                    await load(more: true)
                                } }
                            }
                        }
                        .listStyle(.plain).refreshable { await load() }
                        .task(id: needsCompleteDiary) {
                            if needsCompleteDiary && cursor != nil { await load() }
                        }
                    } detail: {
                        if let entry = highlighted {
                            memory(entry, compact: false)
                        } else if !loadingPage {
                            Label("Diario", systemImage: "book.closed.fill").font(.headline)
                            Text(entries
                                .isEmpty ? "Todavía no hay recuerdos. El primero siempre es especial." :
                                "No hay recuerdos de esta categoría.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .toolbar {
                if busy && saveStage != "Guardando…" {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { stopSave() }
                    }
                } else if homeSheet != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cerrar") { dismiss() }
                            .accessibilityIdentifier("diary.close")
                            .disabled(busy)
                    }
                } else if editorExpanded && !pets.pets.isEmpty {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") {
                        draftID = UUID()
                        title = ""
                        note = ""
                        selectedPhotos = []
                        cameraPhotos = []
                        pickedClips = []
                        recordedClips = []
                        editorExpanded = false
                        UserDefaults.standard.set(false, forKey: editorStorageKey)
                    }.disabled(busy) }
                }
                if editorExpanded && !pets.pets.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { startSave() } label: {
                            if let sentPercent {
                                Text(LocalizedStringKey(saveStage)) + Text(verbatim: " \(sentPercent)%")
                            } else {
                                Text(LocalizedStringKey(busy ? saveStage : "Guardar"))
                            }
                        }
                        .disabled(busy ||
                            (title.isEmpty && note.isEmpty && selectedPhotos.isEmpty && cameraPhotos
                                .isEmpty && pickedClips.isEmpty && recordedClips.isEmpty))
                    }
                }
            }
            .toolbar(homeSheet != nil || editorExpanded ? .visible : .hidden, for: .navigationBar)
            .interactiveDismissDisabled(homeSheet != nil && busy)
            .alert("Un recuerdo nuevo", isPresented: Binding(
                get: { saveFailure != nil },
                set: { if !$0 { saveFailure = nil } }
            )) {
                Button("Cerrar", role: .cancel) { saveFailure = nil }
            } message: { Text(LocalizedStringKey(saveFailure ?? "")) }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: pets.selectedPetID) {
                editorExpanded = homeSheet == .photo ||
                    (homeSheet == nil && UserDefaults.standard.bool(forKey: editorStorageKey))
                diaryFilter = "Todos"
                if homeSheet == .photo && !promptedForPhoto {
                    promptedForPhoto = true
                    showPhotoSources = true
                }
                await load()
            }
            .confirmationDialog("Añadir fotografía", isPresented: $showPhotoSources, titleVisibility: .visible) {
                #if DEBUG && targetEnvironment(simulator)
                    if PawlyApp.usesFixtureFiles {
                        Button {
                            let data = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40))
                                .pngData { $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }
                            cameraPhotos.append(data)
                        } label: { Text(verbatim: "Fixture") }
                    }
                #endif
                Button("Elegir de la galería") { showPhotoPicker = true }
                Button("Hacer foto") { launchCamera = true }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Elige la cámara o la galería del dispositivo.") }
            .onChange(of: attachments) { current in
                attachmentOrder.removeAll { !current.contains($0) }
                for item in current where !attachmentOrder.contains(item) { attachmentOrder.append(item) }
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $selectedPhotos,
                maxSelectionCount: max(1, 8 - cameraPhotos.count),
                selectionBehavior: .ordered,
                matching: .images
            )
        }
    }

    @MainActor private func load(more: Bool = false) async {
        guard let pet = pets.selectedPet else { entries = []
            cursor = nil
            return
        }
        guard !more || (!loadingPage && cursor != nil) else { return }
        let id = UUID()
        pageRequest = id
        loadingPage = true
        error = nil
        defer { if pageRequest == id { loadingPage = false } }
        do {
            var page = try await pets.diaryPage(pet, after: more ? cursor : nil)
            // Dates and categories live inside the Android-compatible JSON payload.
            // Fetch the remaining pages for searches and non-default sorting.
            while needsCompleteDiary, let next = page.next {
                guard pageRequest == id, !Task.isCancelled else { return }
                let batch = try await pets.diaryPage(pet, after: next)
                page.rows += batch.rows
                page.next = batch.next
            }
            guard pageRequest == id, !Task.isCancelled, pets.selectedPet == pet else { return }
            let previous = more ? entries : []
            var seen = Set(previous.map(\.id))
            entries = previous + page.rows.filter { seen.insert($0.id).inserted }
            cursor = page.next
        } catch {
            if pageRequest == id && !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
        }
    }

    @MainActor private func startSave() {
        guard !busy, let pet = pets.selectedPet, let uid = Auth.auth().currentUser?.uid else { return }
        guard !PawlyConnectivity.shared.offline else {
            saveFailure = "Comprueba la conexión y vuelve a intentarlo."
            return
        }
        let id = draftID
        saveTask = Task {
            await add(pet: pet, uid: uid, id: id)
        }
    }

    // Some SDK operations do not resume immediately on cancellation. Release the editor
    // independently and check cancellation before every write and UI update.
    @MainActor private func stage(_ label: String, seconds: UInt64) throws {
        try Task.checkCancellation()
        deadline?.cancel()
        saveStage = label
        deadline = Task {
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            stopSave()
            saveFailure = label == "Guardando…" ? "diary.save.unconfirmed" : "diary.media.timeout"
        }
    }

    @MainActor private func stopSave() {
        saveTask?.cancel()
        finishSave()
    }

    @MainActor private func finishSave() {
        deadline?.cancel()
        deadline = nil
        saveTask = nil
        currentTransfer = nil
        sentPercent = nil
        saveStage = "Guardando…"
    }

    @MainActor private func sendClip(_ clip: PawlyRecordedClip, owner: String) async throws -> String {
        try stage("diary.media.prepare", seconds: 60)
        let transfer = UUID()
        currentTransfer = transfer
        defer {
            if currentTransfer == transfer {
                currentTransfer = nil
                sentPercent = nil
            }
        }
        return try await clip.upload(owner: owner) { update in
            Task { @MainActor in
                guard currentTransfer == transfer, saveStage != "diary.media.register" else { return }
                switch update {
                case .authorizing:
                    if saveStage == "diary.media.prepare" { try? stage("diary.media.connect", seconds: 30) }
                case .sending(let percent):
                    guard saveStage != "diary.media.process", percent > (sentPercent ?? -1) else { return }
                    sentPercent = percent
                    // Count inactivity, not the total duration of a slow upload.
                    try? stage("diary.media.video", seconds: 60)
                case .processing:
                    sentPercent = nil
                    try? stage("diary.media.process", seconds: 60)
                case .registering:
                    sentPercent = nil
                    try? stage("diary.media.register", seconds: 30)
                }
            }
        }
    }

    @MainActor private func add(pet: PawlyPet, uid: String, id: UUID) async {
        do {
            let uploader = PawlyAttachmentDraft.photoUploader(owner: uid, folder: "diary-photos")
            var urls: [String] = []
            for item in selectedPhotos {
                try stage("diary.media.photo", seconds: 90)
                guard let data = try await item.loadTransferable(type: Data.self)
                else { throw PawlyMediaError.invalidImage }
                try Task.checkCancellation()
                urls.append(try await uploader.uploadImage(
                    data,
                    folder: "diary-photos",
                    ownerUID: uid
                ))
            }
            for data in cameraPhotos {
                try stage("diary.media.photo", seconds: 90)
                urls.append(try await uploader.uploadImage(
                    data,
                    folder: "diary-photos",
                    ownerUID: uid
                ))
            }
            var clips: [String] = []
            for item in pickedClips {
                try stage("diary.media.prepare", seconds: 60)
                guard let clip = try await item.loadTransferable(type: PawlyRecordedClip.self)
                else { throw PawlyMediaError.unsupportedVideo }
                clips.append(try await sendClip(clip, owner: uid))
            }
            for recorded in recordedClips {
                clips.append(try await sendClip(recorded, owner: uid))
            }
            try stage("Guardando…", seconds: 30)
            guard Auth.auth().currentUser?.uid == uid, pets.selectedPet?.id == pet.id,
                  pets.selectedPet?.ownerUID == pet.ownerUID else { throw PawlyStoreError.noSharedAccess }
            let uploaded = urls + clips
            let draft = attachments
            let order = attachmentOrder.compactMap { draft.firstIndex(of: $0) }
            let payload: [String: Any] = [
                "mediaOrder": order + uploaded.indices.filter { !order.contains($0) },
                "pawlyDiaryVersion": 1,
                "title": title.trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty ?
                    (note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Un recuerdo especial" : note
                        .trimmingCharacters(in: .whitespacesAndNewlines).prefix(48).description) : title
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                "text": note.trimmingCharacters(in: .whitespacesAndNewlines),
                "category": category,
                "date": Int64(date.timeIntervalSince1970 * 1000),
                "photos": urls, "videoUrls": clips, "videoUrl": clips.first ?? ""
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            guard let raw = String(data: data, encoding: .utf8) else { throw PawlyMediaError.invalidImage }
            try await pets.addDiaryEntry(raw, pet: pet, draftID: id)
            try Task.checkCancellation()
            finishSave()
            draftID = UUID()
            if homeSheet == .photo {
                dismiss()
                return
            }
            title = ""
            note = ""
            category = "Paseos"
            selectedPhotos = []
            cameraPhotos = []
            pickedClips = []
            recordedClips = []
            attachmentOrder = []
            editorExpanded = false
            if homeSheet == nil { UserDefaults.standard.set(false, forKey: editorStorageKey) }
            highlightedID = "entry_\(id.uuidString)"
            await load()
        } catch let saveError {
            guard !Task.isCancelled else { return }
            finishSave()
            saveFailure = PawlyServiceMessage.key(for: saveError)
        }
    }
    private func remove(_ entry: PawlyDiaryEntry) {
        guard let pet = pets.selectedPet else { return }
        Task { @MainActor in
            do {
                try await pets.deleteDiaryEntry(entry.id, pet: pet)
                await load()
            } catch let deleteError {
                self.error = deleteError.localizedDescription
            }
        }
    }
}
