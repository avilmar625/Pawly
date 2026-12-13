import SwiftUI
import UIKit
import Foundation
import UserNotifications
import Combine
import FirebaseAuth
import FirebaseFirestore

@MainActor final class PawlyReminderStore: ObservableObject {
    static let shared = PawlyReminderStore(
        repository: FirestoreReminderRepository(),
        defaults: .standard,
        center: .current()
    )
    @Published private(set) var reminders: [PawlyLocalReminder] = []
    @Published var statusMessage: String?
    private let center: UNUserNotificationCenter?
    private let defaults: UserDefaults
    private let repository: any PawlyReminderRepository
    private var agendaListener: PawlyObservation?
    private var agendaPath: String?
    @Published private(set) var systemAllowsNotifications = false
    private var activeUID: String?
    private var key: String { "pawly.localReminders.\(activeUID ?? "local")" }

    init(repository: any PawlyReminderRepository, defaults: UserDefaults, center: UNUserNotificationCenter? = nil) {
        self.repository = repository
        self.defaults = defaults
        self.center = center
        activeUID = repository.uid
        loadStored()
        rescheduleAll()
    }
    func loadForCurrentUser() {
        let uid = repository.uid
        guard uid != activeUID else { return }
        stopListening()
        center?.removeAllPendingNotificationRequests()
        activeUID = uid
        loadStored()
        rescheduleAll()
    }
    func exportBackupData() -> Data? {
        try? JSONEncoder().encode(reminders)
    }

    func importBackupData(_ data: Data) throws {
        let values = try JSONDecoder().decode([PawlyLocalReminder].self, from: data)
        guard values.count <= 500 else { throw PawlyReminderBackupError.tooMany }
        loadForCurrentUser()
        reminders = PawlyBackupPolicy.addingMissing(values, to: reminders) { [$0.petScope ?? $0.petName, $0.id] }
        persist()
        rescheduleAll()
    }
    func listenAgenda(ownerUID: String, petID: String, petName: String) {
        let path = "sharedPets/\(ownerUID)_\(petID)/agenda"
        guard path != agendaPath else { return }
        agendaListener?.remove()
        agendaPath = path
        let account = activeUID
        agendaListener = repository.observe(path: path, petName: petName) { [weak self] result in
            guard let self, self.agendaPath == path, self.activeUID == account,
                  account == self.repository.uid else { return }
            switch result {
            case let .failure(error): self.statusMessage = PawlyServiceMessage.key(for: error)
            case let .success(remote):
                self.reminders = PawlyAgendaCache.merge(
                    local: self.reminders,
                    remote: remote,
                    scope: path,
                    name: petName
                )
                self.persist()
                self.rescheduleAll()
                self.statusMessage = "Agenda sincronizada con la mascota."
            }
        }
    }
    func stopListening() { agendaListener?.remove()
        agendaListener = nil
        agendaPath = nil
    }
    private func loadStored() {
        if let data = defaults.data(forKey: key), let values = try? JSONDecoder().decode(
            [PawlyLocalReminder].self,
            from: data
        ) { reminders = values }
        else { reminders = [] }
    }
    func requestPermission() async -> String {
        guard let center else { return "" }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            statusMessage = granted ? "Notificaciones activadas en este dispositivo." : "Permiso denegado. Actívalo en Ajustes de iOS."
            if granted { rescheduleAll()
                PawlyAppDelegate.registerForRemoteNotifications()
            }
        }
        catch {
            statusMessage = PawlyServiceMessage.key(for: error)
        }
        refreshAuthorizationStatus()
        return statusMessage ?? ""
    }
    func refreshAuthorizationStatus() {
        guard let center else { return }
        Task {
            let settings = await center.notificationSettings()
            systemAllowsNotifications = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        }
    }

    func scope(for pet: PawlyPet) -> String? {
        guard let uid = repository.uid else { return nil }
        return "sharedPets/\(pet.ownerUID ?? uid)_\(pet.id)/agenda"
    }

    func items(for pet: PawlyPet?) -> [PawlyLocalReminder] {
        guard let pet, let path = scope(for: pet) else { return [] }
        return reminders.filter { $0.belongs(to: path, name: pet.name) }.sorted { $0.date < $1.date }
    }

    func save(_ reminder: PawlyLocalReminder, pet: PawlyPet) async throws {
        loadForCurrentUser()
        guard let path = scope(for: pet), let uid = activeUID else { throw PawlyStoreError.notSignedIn }
        var item = reminder
        item.petScope = path
        if repository.verified {
            try await repository.save(item, path: path, uid: uid)
            item.synced = true
        }
        guard activeUID == uid, repository.uid == uid else { return }
        reminders.removeAll { $0.id == item.id && $0.belongs(to: path, name: pet.name) }
        reminders.append(item)
        persist()
        rescheduleAll()
    }

    func toggle(_ item: PawlyLocalReminder) {
        guard let index = reminders.firstIndex(where: { $0.id == item.id && $0.petScope == item.petScope })
        else { return }
        reminders[index].completed.toggle()
        persist()
        rescheduleAll()
    }

    func remove(id: String, pet: PawlyPet) async throws {
        guard let path = scope(for: pet), let uid = activeUID else { return }
        let local = items(for: pet).first { $0.id == id }
        if repository.verified && local?.synced != false {
            try await repository.remove(path: path, id: id)
        }
        guard activeUID == uid, repository.uid == uid else { return }
        reminders.removeAll { $0.id == id && $0.belongs(to: path, name: pet.name) }
        persist()
        rescheduleAll()
    }
    func cancelAllNotifications() { center?.removeAllPendingNotificationRequests()
        statusMessage = "Avisos pausados. Los recordatorios siguen guardados."
    }
    private func persist() { if let data = try? JSONEncoder().encode(reminders) { defaults.set(
        data,
        forKey: key
    ) } }
    func rescheduleAll() {
        guard let center else { return }
        center.removeAllPendingNotificationRequests()
        guard defaults.object(forKey: "pawly.notificationsEnabled") as? Bool != false else { return }
        for occurrence in PawlyNotificationSchedule.requests(for: reminders, after: Date(), calendar: .current) {
            let item = occurrence.reminder
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = [item.petName, item.notes.isEmpty ? item.category : item.notes].joined(separator: " · ")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: occurrence.components,
                repeats: occurrence.repeats
            )
            center.add(UNNotificationRequest(
                identifier: occurrence.identifier,
                content: content,
                trigger: trigger
            )) { [weak self] error in
                if let error { Task { @MainActor in
                    self?.statusMessage = PawlyServiceMessage.key(for: error)
                } }
            }
        }
    }
}

struct PawlyRemindersView: View {
    @StateObject private var store = PawlyReminderStore.shared
    @EnvironmentObject private var pets: PawlyPetStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("pawly.notificationsEnabled") private var noticesEnabled = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing: PawlyLocalReminder?
    @State private var showAdd = false
    var body: some View {
        List {
            Section("Agenda compartida") {
                if store.items(for: pets.selectedPet)
                    .isEmpty
                {
                    Text("Todavía no tienes avisos. Crea uno para vacunas, medicación, revisiones o cualquier cuidado.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(store.items(for: pets.selectedPet)) { item in
                    let layout = typeSize
                        .isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                        AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        Button { store.toggle(item) } label: {
                            Image(systemName: item.completed ? "checkmark.circle.fill" : "circle").font(.title2)
                                .foregroundStyle(PawlyColors.primary)
                        }.buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: item.title))
                            .accessibilityValue(item.completed ? Text("Completada") : Text("Pendiente"))
                            .accessibilityHint(item.completed ? Text("ax.undoCare") : Text("Marcar como realizada"))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).strikethrough(item.completed).font(.headline)
                            Text(
                                "\(item.category) · \(item.petName) · \(item.date.formatted(date: .abbreviated, time: .shortened))"
                            )
                            .font(.caption).foregroundStyle(.secondary)
                            if !item.notes.isEmpty { Text(item.notes).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button { editing = item } label: { Label("Editar", systemImage: "pencil").labelStyle(.iconOnly)
                        }.buttonStyle(.borderless)
                        Button(role: .destructive) {
                            guard let pet = pets.selectedPet else { return }
                            Task {
                                do {
                                    try await store.remove(id: item.id, pet: pet)
                                } catch {
                                    store.statusMessage = PawlyServiceMessage.key(for: error)
                                }
                            }
                        } label: { Label("Eliminar recordatorio", systemImage: "trash").labelStyle(.iconOnly) }
                            .buttonStyle(.borderless)
                            .accessibilityValue(Text(verbatim: item.title))
                    }.padding(.vertical, 4)
                }
            }
            Section {
                Button { showAdd = true } label: { Label("Crear recordatorio", systemImage: "plus.circle.fill") }
                    .buttonStyle(.borderless)
                if noticesEnabled && store.systemAllowsNotifications {
                    Label("Avisos activados", systemImage: "checkmark.circle")
                    Button("Pausar avisos de Pawly") {
                        noticesEnabled = false
                        store.cancelAllNotifications()
                        PawlyAppDelegate.disableRemoteNotifications()
                    }
                } else {
                    Button { noticesEnabled = true
                        Task {
                            _ = await store.requestPermission()
                        }
                    } label: {
                        Label("Activar avisos", systemImage: "bell.badge")
                    }.buttonStyle(.borderless)
                }
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: { Label(
                    "Abrir ajustes de notificaciones",
                    systemImage: "gear"
                ) }.buttonStyle(.borderless)
            }
            if let message = store.statusMessage,
               message !=
               "Notificaciones activadas en este dispositivo."
            {
                Section { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Recordatorios").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAdd) { if let pet = pets.selectedPet { form(for: pet) } }
        .sheet(item: $editing) { item in if let pet = pets.selectedPet { form(for: pet, reminder: item) } }
        .onAppear { store.loadForCurrentUser()
            store.refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { if $0 == .active { store.refreshAuthorizationStatus() } }
    }

    private func form(for pet: PawlyPet, reminder: PawlyLocalReminder? = nil) -> some View {
        PawlyReminderForm(petName: pet.name, existing: reminder) { title, date, notes, repeatRule, category in
            try await store.save(
                PawlyLocalReminder(id: reminder?.id ?? UUID().uuidString, title: title, petName: pet.name,
                                   date: date, notes: notes, repeatRule: repeatRule,
                                   completed: reminder?.completed ?? false, category: category),
                pet: pet
            )
        }
    }
}

struct PawlyReminderForm: View {
    @Environment(\.dismiss) private var dismiss
    let petName: String
    var onSave: (String, Date, String, String, String) async throws -> Void
    @State private var busy = false
    @State private var error: String?
    init(
        petName: String,
        existing: PawlyLocalReminder? = nil,
        onSave: @escaping (String, Date, String, String, String) async throws -> Void
    ) {
        self.petName = petName
        self.onSave = onSave
        if let existing {
            _title = State(initialValue: existing.title)
            _date = State(initialValue: existing.date)
            _notes = State(initialValue: existing.notes)
            _repeatRule = State(initialValue: existing.repeatRule)
            _category = State(initialValue: existing.category)
        }
    }
    @State private var title = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var notes = ""
    @State private var repeatRule = "Nunca"
    @State private var category = "Personal"
    var body: some View {
        NavigationStack {
            Form {
                TextField("Qué hay que recordar", text: $title)
                DatePicker("Fecha y hora", selection: $date, in: Date()...)
                Picker("Categoría", selection: $category) { ForEach(
                    ["Personal", "Veterinario", "Cuidado", "Paseo", "Viaje"],
                    id: \.self
                ) { Text(LocalizedStringKey($0)) } }
                TextField("Notas (opcional)", text: $notes, axis: .vertical).lineLimit(2 ... 4)
                Picker("Repetición", selection: $repeatRule) { ForEach(
                    ["Nunca", "Cada día", "Cada semana", "Cada mes", "Cada año"],
                    id: \.self
                ) { Text(LocalizedStringKey($0)) } }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
                LabeledContent("Mascota", value: petName)
            }.disabled(busy).interactiveDismissDisabled(busy).navigationTitle("Recordatorio").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await onSave(
                                title.trimmingCharacters(in: .whitespacesAndNewlines),
                                date,
                                notes,
                                repeatRule,
                                category
                            )
                            dismiss()
                        }
                        catch {
                            self.error = PawlyServiceMessage.key(for: error)
                        }
                    }
                }
                .disabled(busy || title.count > 100 || title.trimmingCharacters(in: .whitespacesAndNewlines)
                    .count < 2 || date <= Date())
                }
            }
        }
    }
}

enum PawlyReminderBackupError: LocalizedError {
    case tooMany
    var errorDescription: String? { "La copia contiene demasiados recordatorios locales." }
}
