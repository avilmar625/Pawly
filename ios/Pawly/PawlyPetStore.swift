import Foundation
import Combine

@MainActor
final class PawlyPetStore: ObservableObject {
    @Published private(set) var pets: [PawlyPet] = []
    @Published var selectedPetID: String? {
        didSet {
            if let uid { defaults?.set(selectedPetID, forKey: Self.selectionKey(uid)) }
        }
    }
    @Published var isLoading = false
    @Published var errorMessage: String?
    private let repository: any PawlyPetRepository
    private let defaults: UserDefaults?
    var uid: String? { repository.uid }
    private var listener: PawlyObservation?
    private var sharedProfileListeners: [String: PawlyObservation] = [:]
    private var session = UUID()
    private var request = UUID()
    private var isListening = false
    var selectedPet: PawlyPet? { pets.first(where: { $0.id == selectedPetID }) ?? pets.first }

    private static func selectionKey(_ uid: String) -> String { "pawly.selectedPetID." + uid }

    convenience init() { self.init(repository: FirestorePetRepository()) }

    init(repository: any PawlyPetRepository, defaults: UserDefaults? = .standard) {
        self.repository = repository
        self.defaults = defaults
        if let uid = repository.uid {
            selectedPetID = defaults?.string(forKey: Self.selectionKey(uid))
        }
    }

    func startListening() {
        stopListening()
        guard let uid else { return }
        isListening = true
        let token = session
        listener = repository.observe(uid: uid) { [weak self] change in
            guard let self, self.session == token, self.uid == uid else { return }
            switch change {
            case let .owned(owned):
                self.pets = owned + self.pets.filter { $0.ownerUID != nil }
                self.syncSharedProfileListeners(uid: uid)
            case let .selection(choice): self.applyRemoteSelection(choice)
            case .invitations:
                Task { [weak self] in
                    guard let self, self.session == token, self.uid == uid else { return }
                    await self.loadPets()
                }
            case let .failure(error): self.errorMessage = PawlyServiceMessage.key(for: error)
            }
        }
        syncSharedProfileListeners(uid: uid)
    }

    private func applyRemoteSelection(_ choice: PawlyPetSelection) {
        let selectedID = choice.id
        let selectedName = choice.name
        let matching = selectedID.flatMap { id in pets.first(where: { $0.id == id }) }
            ?? selectedName.flatMap { name in pets.first(where: { $0.name == name }) }
        if let matching {
            selectedPetID = matching.id
        } else if !pets.contains(where: { $0.id == selectedPetID }) {
            selectedPetID = pets.first?.id
        }
    }

    private func syncSharedProfileListeners(uid: String) {
        guard isListening else { return }
        let sharedPets = pets.filter { $0.ownerUID != nil || $0.isShared }
        let desiredKeys = Set(sharedPets.map { "\($0.ownerUID ?? uid)_\($0.id)" })

        for key in Array(sharedProfileListeners.keys) where !desiredKeys.contains(key) {
            sharedProfileListeners[key]?.remove()
            sharedProfileListeners[key] = nil
        }

        for pet in sharedPets {
            let ownerUID = pet.ownerUID ?? uid
            let key = "\(ownerUID)_\(pet.id)"
            guard sharedProfileListeners[key] == nil else { continue }
            let token = session
            sharedProfileListeners[key] = repository.observeProfile(key: key) { [weak self] name, photo in
                guard let self, self.session == token, self.uid == uid, self.sharedProfileListeners[key] != nil,
                      let index = self.pets.firstIndex(where: { $0.id == pet.id && $0.ownerUID == pet.ownerUID })
                else { return }
                if let name { self.pets[index].name = name }
                if let photo { self.pets[index].photoURL = photo }
            }
        }
    }

    func stopListening() {
        session = UUID()
        request = UUID()
        isLoading = false
        isListening = false
        listener?.remove()
        listener = nil
        sharedProfileListeners.values.forEach { $0.remove() }
        sharedProfileListeners.removeAll()
    }

    private func persistSelectedPet(_ pet: PawlyPet) {
        guard let uid else { return }
        selectedPetID = pet.id
        repository.saveSelection(pet, names: pets.map(\.name), uid: uid) { [weak self] error in
            guard let self, self.uid == uid, self.selectedPetID == pet.id else { return }
            self.errorMessage = "No se pudo sincronizar la mascota seleccionada: \(error.localizedDescription)"
        }
    }

    func loadPets() async {
        guard let uid else { return }
        let token = UUID()
        request = token
        isLoading = true
        defer { if request == token { isLoading = false } }
        do {
            let profiles = try await repository.loadProfiles(uid: uid)
            guard request == token, self.uid == uid, !Task.isCancelled else { return }
            let choice = await repository.loadSelection(uid: uid)
            guard request == token, self.uid == uid, !Task.isCancelled else { return }
            pets = profiles
            syncSharedProfileListeners(uid: uid)
            applyRemoteSelection(choice)
            errorMessage = nil
        } catch {
            if request == token, self.uid == uid, !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    func select(_ pet: PawlyPet) { persistSelectedPet(pet) }

    func savePet(
        name: String,
        breed: String,
        age: String,
        species: String,
        description: String,
        photoURL: String = ""
    ) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { throw PawlyStoreError.invalidPetName }
        let pet = PawlyPet(
            id: UUID().uuidString,
            name: clean,
            breed: breed.trimmingCharacters(in: .whitespacesAndNewlines),
            age: age.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            photoURL: photoURL,
            species: species
        )
        try await repository.insert(pet)
        guard self.uid == uid else { return }
        let updatedOwned = pets.filter { $0.ownerUID == nil && $0.id != pet.id } + [pet]
        pets = updatedOwned + pets.filter { $0.ownerUID != nil }
        persistSelectedPet(pet)
    }
    func updatePet(
        _ original: PawlyPet,
        name: String,
        breed: String,
        age: String,
        species: String,
        description: String,
        photoURL: String
    ) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { throw PawlyStoreError.invalidPetName }
        let updated = PawlyPet(id: original.id, name: clean,
                               breed: breed.trimmingCharacters(in: .whitespacesAndNewlines),
                               age: age.trimmingCharacters(in: .whitespacesAndNewlines),
                               description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                               photoURL: photoURL, species: species, ownerUID: original.ownerUID,
                               isShared: original.isShared)
        try await repository.update(updated)
        guard self.uid == uid else { return }
        pets = pets.map { $0.id == original.id && $0.ownerUID == original.ownerUID ? updated : $0 }
    }

    func deletePet(_ pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard pet.ownerUID == nil else { throw PawlyStoreError.noSharedAccess }
        guard !pet.isShared else { throw PawlyStoreError.sharedPetCannotDelete }
        try await repository.delete(pet)
        guard self.uid == uid else { return }
        pets.removeAll { $0.ownerUID == nil && $0.id == pet.id }
        if selectedPetID == pet.id {
            if let next = pets.first { persistSelectedPet(next) }
            else { selectedPetID = nil }
        }
    }

    func invite(_ username: String, role: String, pet: PawlyPet) async throws {
        guard let uid else { throw PawlyStoreError.notSignedIn }
        guard pet.ownerUID == nil else { throw PawlyStoreError.noSharedAccess }
        guard role == "editor" || role == "reader" else { throw PawlyStoreError.invalidTask }
        try await repository.invitations.ensureSharedPet(pet)
        try await repository.invitations.enableSharedCareSync(for: pet)
        guard self.uid == uid else { throw PawlyStoreError.notSignedIn }
        if let index = pets.firstIndex(where: { $0.id == pet.id && $0.ownerUID == nil }) {
            pets[index].isShared = true
        }
        try await repository.invitations.invite(username, role: role, pet: pet)
    }
    typealias DiaryCursor = PawlyDiaryCursor
    typealias CareCursor = PawlyCareCursor
    func loadCareLogs(_ pet: PawlyPet, limit: Int = 100) async throws -> [PawlyCareLogEntry] {
        try await repository.care.loadCareLogs(pet, limit: limit)
    }
    func carePage(_ pet: PawlyPet, after: CareCursor? = nil, limit: Int = 30) async throws
        -> (rows: [PawlyCareLogEntry], next: CareCursor?)
    {
        try await repository.care.carePage(pet, after: after, limit: limit)
    }
    func dailyCareChanges(_ pet: PawlyPet,
                          interval: DateInterval) async throws -> AsyncThrowingStream<[PawlyCareLogEntry], Error>
    {
        try await repository.care.dailyCareChanges(pet, interval: interval)
    }
    func logCareAction(
        pet: PawlyPet,
        taskTitle: String,
        action: String,
        note: String = "",
        distanceKm: Double? = nil,
        description: String = "",
        walker: String = "",
        photoURLs: [String] = [],
        mapURL: String = "", videoURL: String = ""
    ) async throws -> PawlyCareLogEntry {
        try await repository.care.logCareAction(
            pet: pet,
            taskTitle: taskTitle,
            action: action,
            note: note,
            distanceKm: distanceKm,
            description: description,
            walker: walker,
            photoURLs: photoURLs,
            mapURL: mapURL,
            videoURL: videoURL
        )
    }
    func deleteCareLog(_ id: String, pet: PawlyPet) async throws {
        try await repository.care.deleteCareLog(id, pet: pet)
    }
    func loadPassport(_ pet: PawlyPet) async throws -> [PawlyPassportEntry] {
        try await repository.passport.loadPassport(pet)
    }
    func savePassport(_ e: PawlyPassportEntry, pet: PawlyPet) async throws {
        try await repository.passport.savePassport(e, pet: pet)
    }
    func deletePassport(_ id: String, pet: PawlyPet) async throws {
        try await repository.passport.deletePassport(id, pet: pet)
    }
    func loadTasks(_ pet: PawlyPet) async throws -> [PawlyCareTask] {
        try await repository.routines.loadTasks(pet)
    }
    func taskChanges(_ pet: PawlyPet) async throws -> AsyncThrowingStream<[PawlyCareTask], Error> {
        try await repository.routines.taskChanges(pet)
    }
    func saveTasks(_ tasks: [PawlyCareTask], pet: PawlyPet) async throws {
        try await repository.routines.saveTasks(tasks, pet: pet)
    }
    func routineChecks(pet: PawlyPet, taskIDs: [String],
                       day: String) throws -> AsyncThrowingStream<Set<String>, Error>
    {
        try repository.routines.routineChecks(pet: pet, taskIDs: taskIDs, day: day)
    }
    func setRoutine(_ task: PawlyCareTask, completed: Bool, day: String, pet: PawlyPet) async throws {
        try await repository.routines.setRoutine(task, completed: completed, day: day, pet: pet)
    }
    func deleteTask(_ id: String, pet: PawlyPet) async throws {
        try await repository.routines.deleteTask(id, pet: pet)
    }
    func ensureSharedPet(_ pet: PawlyPet) async throws {
        try await repository.invitations.ensureSharedPet(pet)
    }
    func pendingInvitations() async throws -> [PawlyPetInvitation] {
        try await repository.invitations.pendingInvitations()
    }
    func respondToInvitation(_ invitation: PawlyPetInvitation, accept: Bool) async throws {
        try await repository.invitations.respondToInvitation(invitation, accept: accept)
    }
    func loadDiary(_ pet: PawlyPet) async throws -> [PawlyDiaryEntry] {
        try await repository.diary.loadDiary(pet)
    }
    func diaryPage(_ pet: PawlyPet, after: DiaryCursor? = nil, limit: Int = 30) async throws
        -> (rows: [PawlyDiaryEntry], next: DiaryCursor?)
    {
        try await repository.diary.diaryPage(pet, after: after, limit: limit)
    }
    func addDiaryEntry(_ text: String, pet: PawlyPet, draftID: UUID) async throws {
        try await repository.diary.addDiaryEntry(text, pet: pet, draftID: draftID)
    }
    func galleryPage(_ pet: PawlyPet, newest: Bool,
                     after cursor: PawlyGalleryCursor?) async throws -> PawlyGalleryPage
    {
        try await repository.gallery.galleryPage(pet, newest: newest, after: cursor)
    }
    func addGalleryMedia(_ pet: PawlyPet, image: String, video: String) async throws {
        try await repository.gallery.addGalleryMedia(pet, image: image, video: video)
    }
    func deleteDiaryEntry(_ id: String, pet: PawlyPet) async throws {
        try await repository.diary.deleteDiaryEntry(id, pet: pet)
    }
}
