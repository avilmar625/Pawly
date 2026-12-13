import SwiftUI
import UniformTypeIdentifiers
import FirebaseAuth
import FirebaseFirestore

@MainActor
enum PawlyBackupManager {
    static func exportBackup(using repository: any PawlyBackupRepository = FirestoreBackupRepository()) async throws
        -> URL
    {
        guard let uid = repository.uid else { throw PawlyBackupError.notSignedIn }
        var envelope = try await repository.snapshot(uid: uid)
        guard repository.uid == uid else { throw PawlyBackupError.accountMismatch }
        envelope["format"] = PawlyBackupPolicy.format
        envelope["version"] = PawlyBackupPolicy.version
        envelope["exportedAt"] = Int64(Date().timeIntervalSince1970 * 1000)
        envelope["uid"] = uid
        let data = try PawlyBackupPolicy.encode(envelope)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("Pawly-backup-\(formatter.string(from: Date())).json")
        try data.write(to: file, options: .atomic)
        return file
    }

    static func restoreBackup(
        from data: Data,
        using repository: any PawlyBackupRepository = FirestoreBackupRepository()
    ) async throws -> PawlyBackupReport {
        guard let uid = repository.uid else { throw PawlyBackupError.notSignedIn }
        let payload = try PawlyBackupPolicy.decode(data, for: uid)
        let reminders = try localValues(PawlyLocalReminder.self, key: "localRemindersBase64", in: payload)
        guard reminders.count <= 500,
              reminders.allSatisfy({ PawlyBackupPolicy.validID($0.id) }) else { throw PawlyBackupError.invalidFormat }
        let localPlaces = try localValues(PawlySavedPlace.self, key: "localSavedPlacesBase64", in: payload)
        let collections = payload["exploreCollections"] as? [[String: Any]] ?? []
        let legacy = collections.first { $0["id"] as? String == "ios-favourites" }?["data"] as? [String: Any]
        let oldPlaces = try PawlySavedPlace.decodeEntries(legacy?["entries"] as? [String] ?? [])
        let savedPlaces = PawlyBackupPolicy.addingMissing(oldPlaces, to: localPlaces) { $0.id }
        guard savedPlaces.count <= 100 else { throw PawlyBackupError.invalidFormat }

        return try await repository.restore(payload, uid: uid, reminders: reminders, savedPlaces: savedPlaces)
    }

    private static func localValues<T: Decodable>(_ type: T.Type, key: String,
                                                  in payload: [String: Any]) throws -> [T]
    {
        guard let raw = payload[key] else { return [] }
        guard let encoded = raw as? String else { throw PawlyBackupError.invalidFormat }
        if encoded.isEmpty { return [] }
        guard let data = Data(base64Encoded: encoded) else { throw PawlyBackupError.invalidFormat }
        return try JSONDecoder().decode([T].self, from: data)
    }

}

struct PawlyBackupReport {
    let petCount: Int
    let restoredDocuments: Int
    let skippedCareLogs: Int
}

struct PawlyBackupView: View {
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var busy = false
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        Form {
            Section("Copia de seguridad") {
                Text(
                    "Exporta los datos de tu cuenta y de las mascotas que administras. El archivo incluye perfiles, pasaporte, rutinas, agenda, diario, gastos, favoritos y recordatorios locales."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                Button {
                    Task {
                        await createBackup()
                    }
                } label: {
                    HStack {
                        if busy { ProgressView() }
                        Label("Crear copia de seguridad", systemImage: "square.and.arrow.up")
                    }
                }.disabled(busy)
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Compartir o guardar el archivo", systemImage: "square.and.arrow.up.on.square")
                    }
                }
            }
            Section("Restaurar") {
                Button {
                    #if DEBUG && targetEnvironment(simulator)
                        if PawlyApp.usesFixtureFiles, let exportURL {
                            Task {
                                await restoreBackup(exportURL)
                            }
                            return
                        }
                    #endif
                    importing = true
                } label: {
                    Label("Seleccionar archivo de copia", systemImage: "square.and.arrow.down")
                }.disabled(busy)
                Text(
                    "La restauración solo acepta copias de esta misma cuenta y combina los datos recuperables sin borrar registros que ya existan."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Section("Qué debes saber") {
                Text(
                    "Las fotografías y vídeos se conservan como enlaces de Cloudinary, no se descargan dentro del archivo. Los registros de actividad de cuidados se incluyen para consulta, pero no se recrean porque las reglas de seguridad exigen conservar la autoría original."
                )
                .font(.caption).foregroundStyle(.secondary)
                Text("La copia no incluye credenciales, contraseñas ni el archivo de configuración de Firebase.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message {
                Section {
                    Text(LocalizedStringKey(message)).foregroundStyle(isError ? .red : PawlyColors.primary)
                        .accessibilityIdentifier(isError ? "backup.error" : "backup.result")
                }
            }
        }
        .navigationTitle("Copias de seguridad")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    await restoreBackup(url)
                }
            case .failure(let error):
                message = PawlyServiceMessage.key(for: error)
                isError = true
            }
        }
    }

    @MainActor private func createBackup() async {
        busy = true
        defer { busy = false }
        do {
            exportURL = try await PawlyBackupManager.exportBackup()
            message = "Copia creada correctamente. Guárdala en un lugar seguro."
            isError = false
        } catch {
            message = PawlyServiceMessage.key(for: error)
            isError = true
        }
    }

    @MainActor private func restoreBackup(_ url: URL) async {
        busy = true
        defer { busy = false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let size, size <= PawlyBackupPolicy.maximumBytes else { throw PawlyBackupError.tooLarge }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let report = try await PawlyBackupManager.restoreBackup(from: data)
            message = "Restauración finalizada: \(report.petCount) mascotas revisadas y \(report.restoredDocuments) registros incorporados. \(report.skippedCareLogs) registros de actividad no se han recreado por seguridad."
            isError = false
        } catch {
            message = PawlyServiceMessage.key(for: error)
            isError = true
        }
    }
}
