import Foundation

@MainActor protocol PawlyCareRepository {
    func loadCareLogs(_ pet: PawlyPet, limit: Int) async throws -> [PawlyCareLogEntry]
    func carePage(_ pet: PawlyPet, after: PawlyCareCursor?, limit: Int) async throws
        -> (rows: [PawlyCareLogEntry], next: PawlyCareCursor?)
    func dailyCareChanges(_ pet: PawlyPet,
                          interval: DateInterval) async throws -> AsyncThrowingStream<[PawlyCareLogEntry], Error>
    func logCareAction(
        pet: PawlyPet,
        taskTitle: String,
        action: String,
        note: String,
        distanceKm: Double?,
        description: String,
        walker: String,
        photoURLs: [String],
        mapURL: String, videoURL: String
    ) async throws -> PawlyCareLogEntry
    func deleteCareLog(_ id: String, pet: PawlyPet) async throws
}

@MainActor protocol PawlyDiaryRepository {
    func loadDiary(_ pet: PawlyPet) async throws -> [PawlyDiaryEntry]
    func diaryPage(_ pet: PawlyPet, after: PawlyDiaryCursor?, limit: Int) async throws
        -> (rows: [PawlyDiaryEntry], next: PawlyDiaryCursor?)
    func addDiaryEntry(_ text: String, pet: PawlyPet, draftID: UUID) async throws
    func deleteDiaryEntry(_ id: String, pet: PawlyPet) async throws
}

@MainActor protocol PawlyGalleryRepository {
    func galleryPage(_ pet: PawlyPet, newest: Bool, after cursor: PawlyGalleryCursor?) async throws -> PawlyGalleryPage
    func addGalleryMedia(_ pet: PawlyPet, image: String, video: String) async throws
}

@MainActor protocol PawlyInvitationRepository {
    func enableSharedCareSync(for pet: PawlyPet) async throws
    func ensureSharedPet(_ pet: PawlyPet) async throws
    func invite(_ username: String, role: String, pet: PawlyPet) async throws
    func pendingInvitations() async throws -> [PawlyPetInvitation]
    func respondToInvitation(_ invitation: PawlyPetInvitation, accept: Bool) async throws
}

@MainActor protocol PawlyPassportRepository {
    func loadPassport(_ pet: PawlyPet) async throws -> [PawlyPassportEntry]
    func savePassport(_ e: PawlyPassportEntry, pet: PawlyPet) async throws
    func deletePassport(_ id: String, pet: PawlyPet) async throws
}

@MainActor protocol PawlyRoutineRepository {
    func loadTasks(_ pet: PawlyPet) async throws -> [PawlyCareTask]
    func taskChanges(_ pet: PawlyPet) async throws -> AsyncThrowingStream<[PawlyCareTask], Error>
    func saveTasks(_ tasks: [PawlyCareTask], pet: PawlyPet) async throws
    func routineChecks(pet: PawlyPet, taskIDs: [String],
                       day: String) throws -> AsyncThrowingStream<Set<String>, Error>
    func setRoutine(_ task: PawlyCareTask, completed: Bool, day: String, pet: PawlyPet) async throws
    func deleteTask(_ id: String, pet: PawlyPet) async throws
}
