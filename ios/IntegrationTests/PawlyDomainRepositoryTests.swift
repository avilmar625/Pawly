import FirebaseFirestore
import XCTest
@testable import Pawly

private enum FixtureError: Error { case denied }

@MainActor private final class FakeAgenda: PawlyReminderRepository {
    var uid: String? = "A"
    var verified = true
    var fail = false
    var writes: [String] = []
    var receive: PawlyAgendaUpdate?
    var stopped = 0

    func observe(path: String, petName: String, receive: @escaping PawlyAgendaUpdate) -> PawlyObservation {
        self.receive = receive
        return PawlyObservation { [weak self] in self?.stopped += 1 }
    }

    func save(_ item: PawlyLocalReminder, path: String, uid: String) async throws {
        if fail { throw FixtureError.denied }
        writes.append(path + "/" + item.id)
    }

    func remove(path: String, id: String) async throws {
        if fail { throw FixtureError.denied }
        writes.append("delete " + path + "/" + id)
    }
}

@MainActor private final class FakeBackup: PawlyBackupRepository {
    var uid: String? = "A"
    var input: [String: Any] = ["profile": ["displayName": "Eva"], "pets": []]
    var switchAccount = false
    var imports: [[PawlyLocalReminder]] = []

    func snapshot(uid: String) async throws -> [String: Any] {
        if switchAccount { self.uid = "B" }
        return input
    }

    func restore(_ payload: [String: Any], uid: String, reminders: [PawlyLocalReminder],
                 savedPlaces: [PawlySavedPlace]) async throws -> PawlyBackupReport
    {
        imports.append(reminders)
        return PawlyBackupReport(petCount: 0, restoredDocuments: reminders.count, skippedCareLogs: 0)
    }
}

@MainActor private final class FakeHistory: PawlyCareHistory {
    let chunks: [[PawlyCareRecord]]
    var requests: [(String?, Int)] = []
    init(_ chunks: [[PawlyCareRecord]]) { self.chunks = chunks }
    func fetch(after: PawlyCareCursor?, limit: Int) async throws -> [PawlyCareRecord] {
        requests.append((after?.id, limit))
        guard requests.count <= chunks.count else { throw FixtureError.denied }
        return chunks[requests.count - 1]
    }
}

@MainActor final class PawlyDomainRepositoryTests: XCTestCase {
    private let pet = PawlyPet(
        id: "dog",
        name: "Uma",
        breed: "",
        age: "",
        description: "",
        photoURL: "",
        species: "Perro"
    )
    private var reminder: PawlyLocalReminder {
        PawlyLocalReminder(id: "one", title: "Paseo", petName: "Uma", date: Date(timeIntervalSince1970: 100),
                           notes: "Local", repeatRule: "Cada día")
    }

    private func store(_ repo: FakeAgenda) throws -> PawlyReminderStore {
        let suite = "pawly-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return PawlyReminderStore(repository: repo, defaults: defaults)
    }

    func testRemoteUpdateMaintainsLocalCompletionAndDeletionRemovesOnlySyncedRows() async throws {
        let repo = FakeAgenda()
        let store = try store(repo)
        try await store.save(reminder, pet: pet)
        XCTAssertEqual(repo.writes, ["sharedPets/A_dog/agenda/one"])
        store.toggle(try XCTUnwrap(store.reminders.first))
        store.listenAgenda(ownerUID: "A", petID: "dog", petName: pet.name)
        var remote = reminder
        remote.title = "Más tarde"
        remote.notes = ""
        remote.repeatRule = "Nunca"
        repo.receive?(.success([remote]))
        XCTAssertEqual(store.items(for: pet).map(\.title), ["Más tarde"])
        XCTAssertTrue(try XCTUnwrap(store.reminders.first).completed)
        XCTAssertEqual(store.reminders.first?.notes, "Local")
        XCTAssertEqual(store.reminders.first?.repeatRule, "Cada día")
        repo.verified = false
        var local = reminder
        local.id = "local"
        try await store.save(local, pet: pet)
        repo.receive?(.success([]))
        XCTAssertEqual(store.reminders.map(\.id), ["local"])
        XCTAssertEqual(repo.writes.count, 1)
    }

    func testRejectedWriteOrDeleteDoesNotChangeLocalAgenda() async throws {
        let repo = FakeAgenda()
        let store = try store(repo)
        try await store.save(reminder, pet: pet)
        repo.fail = true
        var changed = reminder
        changed.title = "Otro"
        do {
            try await store.save(changed, pet: pet)
            XCTFail("Missing save failure")
        } catch FixtureError.denied {}
        do {
            try await store.remove(id: reminder.id, pet: pet)
            XCTFail("Missing delete failure")
        } catch FixtureError.denied {}
        XCTAssertEqual(store.reminders.map(\.title), ["Paseo"])
    }

    func testLateListenerCannotOverwriteAnotherAccountAndLocalCacheIsScoped() async throws {
        let repo = FakeAgenda()
        let store = try store(repo)
        try await store.save(reminder, pet: pet)
        store.listenAgenda(ownerUID: "A", petID: "dog", petName: pet.name)
        let late = try XCTUnwrap(repo.receive)
        repo.uid = "B"
        store.loadForCurrentUser()
        store.listenAgenda(ownerUID: "A", petID: "dog", petName: pet.name)
        late(.success([reminder]))
        XCTAssertTrue(store.reminders.isEmpty)
        XCTAssertEqual(repo.stopped, 1)
        repo.uid = "A"
        store.loadForCurrentUser()
        XCTAssertEqual(store.reminders.map(\.id), ["one"])
    }

    func testExportAndRestorePreserveReminderAndRejectMismatchedOwner() async throws {
        let repo = FakeBackup()
        repo.input["localRemindersBase64"] = try JSONEncoder().encode([reminder]).base64EncodedString()
        let url = try await PawlyBackupManager.exportBackup(using: repo)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)
        let report = try await PawlyBackupManager.restoreBackup(from: data, using: repo)
        XCTAssertEqual(report.restoredDocuments, 1)
        XCTAssertEqual(repo.imports.first?.first?.notes, "Local")
        repo.uid = "B"
        do {
            _ = try await PawlyBackupManager.restoreBackup(from: data, using: repo)
            XCTFail("Imported another user's backup")
        } catch PawlyBackupError.accountMismatch {}
        XCTAssertEqual(repo.imports.count, 1)
    }

    func testMalformedBackupAndChangedExportSessionNeverReachRestore() async throws {
        let repo = FakeBackup()
        repo.switchAccount = true
        do {
            _ = try await PawlyBackupManager.exportBackup(using: repo)
            XCTFail("Export survived an account switch")
        } catch PawlyBackupError.accountMismatch {}
        let invalid = try PawlyBackupPolicy.encode(["format": PawlyBackupPolicy.format,
                                                    "version": PawlyBackupPolicy.version, "profile": [:], "pets": [],
                                                    "uid": "B",
                                                    "localRemindersBase64": "!!!"])
        do {
            _ = try await PawlyBackupManager.restoreBackup(from: invalid, using: repo)
            XCTFail("Imported invalid data")
        } catch PawlyBackupError.invalidFormat {}
        XCTAssertTrue(repo.imports.isEmpty)
    }

    func testFrozenBackupPreservesServerTimestampAndNestedValues() throws {
        let timestamp = Timestamp(seconds: 31, nanoseconds: 123)
        let raw = try PawlyBackupFields(["updatedAt": FieldValue.serverTimestamp(),
                                         "list": [timestamp, NSNull(), true] as [Any]])
        XCTAssertTrue(try XCTUnwrap(raw.values["updatedAt"] as? FieldValue).isEqual(FieldValue.serverTimestamp()))
        let list = try XCTUnwrap(raw.values["list"] as? [Any])
        XCTAssertEqual((list[0] as? Timestamp)?.nanoseconds, 123)
        XCTAssertTrue(list[1] is NSNull)
        XCTAssertEqual(list[2] as? Bool, true)
    }

    private func record(_ id: String, _ nanos: Int32 = 0, valid: Bool = true) -> PawlyCareRecord {
        let cursor = PawlyCareCursor(timestamp: Timestamp(seconds: 42, nanoseconds: nanos), id: id)
        let row = PawlyCareLogEntry(id: id, taskTitle: "Paseo", action: "Paseo", actorUID: "A",
                                    actorName: "Eva", occurredAt: nil, note: "", distanceKm: nil,
                                    mapURL: "", description: "", walker: "", photoURLs: [])
        return PawlyCareRecord(cursor: cursor, entry: valid ? row : nil)
    }

    func testCursorResumesBothHistoriesAfterLastConsumedRowIncludingTies() async throws {
        let shared = FakeHistory([[record("a", 1), record("z")], []])
        let old = FakeHistory([[record("z"), record("b")], [record("b")]])
        let first = try await PawlyCarePager.page(sources: [shared, old], after: nil, limit: 2)
        XCTAssertEqual(first.rows.map(\.id), ["a", "z"])
        let cursor = try XCTUnwrap(first.next)
        XCTAssertEqual(cursor.id, "z")
        let second = try await PawlyCarePager.page(sources: [shared, old], after: cursor, limit: 2)
        XCTAssertEqual(second.rows.map(\.id), ["b"])
        XCTAssertNil(second.next)
        for repo in [shared, old] {
            XCTAssertEqual(repo.requests.map { $0.0 }, [nil, "z"])
            XCTAssertEqual(repo.requests.map { $0.1 }, [3, 3])
        }
    }

    func testUndecodableRecordAdvancesCursorAndBadLimitDoesNotRead() async throws {
        let repo = FakeHistory([[record("z", valid: false), record("a")], [record("a")]])
        do {
            _ = try await PawlyCarePager.page(sources: [repo], after: nil, limit: 0)
            XCTFail("Invalid page size")
        } catch PawlyStoreError.invalidTask {}
        XCTAssertTrue(repo.requests.isEmpty)
        let empty = try await PawlyCarePager.page(sources: [repo], after: nil, limit: 1)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertEqual(empty.next?.id, "z")
        let last = try await PawlyCarePager.page(sources: [repo], after: empty.next, limit: 1)
        XCTAssertEqual(last.rows.map(\.id), ["a"])
        XCTAssertNil(last.next)
    }
}
