import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct CareView: View {
    @Environment(\.locale) private var locale
    private let startWithNewEntry: Bool
    private let initialEntryType: String?

    init(startWithNewEntry: Bool = false, initialEntryType: String? = nil) {
        self.startWithNewEntry = startWithNewEntry
        self.initialEntryType = initialEntryType
    }

    @EnvironmentObject private var pets: PawlyPetStore
    @State private var passport: [PawlyPassportEntry] = []
    @State private var tasks: [PawlyCareTask] = []
    @State private var historyCategory = "Todos"
    @State private var showEntry = false
    @State private var selectedType: String?
    @State private var dueDetail: PawlyPassportEntry?
    @State private var sharePDF = false
    @State private var careFormPet: PawlyPet?
    @State private var showTask = false
    @State private var showShare = false
    @State private var exportURL: URL?
    @State private var exportReady = false
    @State private var loading = false
    @State private var exporting = false
    @State private var error: String?

    private var preferenceScope: String {
        "\(Auth.auth().currentUser?.uid ?? "guest").\(pets.selectedPetID ?? "no-pet")"
    }
    private func sectionKey(_ name: String) -> String { "pawly.health.\(preferenceScope).\(name)" }
    private var historyCategories: [String] { ["Todos"] + Set(passport.map(\.type)).sorted() }
    private var filteredPassport: [PawlyPassportEntry] {
        passport.filter { historyCategory == "Todos" || $0.type == historyCategory }
            .sorted {
                if $0.date == $1.date { return $0.createdAtOrder > $1.createdAtOrder }
                return $0.date > $1.date
            }
    }
    private func passportDueDate(_ entry: PawlyPassportEntry) -> Date? {
        guard !entry.nextDoseDate.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: entry.nextDoseDate)
    }
    private func computedPassportStatus(_ entry: PawlyPassportEntry) -> String {
        if entry.status == "VENCIDO" { return "VENCIDO" }
        if let due = passportDueDate(entry) {
            return Calendar.current.startOfDay(for: due) < Calendar.current.startOfDay(for: Date())
                ? "VENCIDO" : "PENDIENTE"
        }
        return entry.status == "PENDIENTE" ? "PENDIENTE" : "REALIZADO"
    }
    private var upcomingEntries: [PawlyPassportEntry] {
        passport.filter { computedPassportStatus($0) != "REALIZADO" }
            .sorted {
                let a = passportDueDate($0) ?? Date.distantFuture
                let b = passportDueDate($1) ?? Date.distantFuture
                if a == b { return $0.createdAtOrder > $1.createdAtOrder }
                return a < b
            }
    }
    private var emergencyEntries: [PawlyPassportEntry] {
        let types: Set<String> = [
            "Microchip",
            "Alergia",
            "Enfermedad",
            "Medicación",
            "Tratamiento",
            "Seguro",
            "Veterinario habitual",
            "Contacto de emergencia"
        ]
        return passport.filter { types.contains($0.type) }
    }
    private var emergencyShareText: String {
        ([
            PawlyLanguage.text("Ficha de emergencia", language: locale.identifier),
            pets.selectedPet?.name ?? "",
            pets.selectedPet?.breed ?? "",
            weightEntries.first.map { Measurement(value: $0.1, unit: UnitMass.kilograms).formatted() } ?? ""
        ].filter { !$0.isEmpty } +
            emergencyEntries.map { "\($0.type): \($0.detail.isEmpty ? $0.title : $0.detail)" })
            .joined(separator: "\n")
    }

    @State private var highlightedID: String?
    private var highlighted: PawlyPassportEntry? {
        filteredPassport.first { $0.id == highlightedID } ?? filteredPassport.first
    }
    private func passportCard(_ entry: PawlyPassportEntry, compact: Bool, selected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(LocalizedStringKey(entry.type))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PawlyColors.primary)
            }
            Text("\(entry.date) · \(entry.detail)").font(.caption)
                .foregroundStyle(.secondary)
            if !compact {
                if !entry.product
                    .isEmpty { Text("Producto: \(entry.product)").font(.caption) }
                if !entry.dose.isEmpty || !entry.frequency.isEmpty {
                    Text([entry.dose, entry.frequency].filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !entry.clinic
                    .isEmpty { Text("Clínica: \(entry.clinic)").font(.caption) }
                if !entry.nextDoseDate.isEmpty {
                    Label(
                        "Próxima dosis: \(entry.nextDoseDate)",
                        systemImage: "calendar"
                    )
                    .font(.caption).foregroundStyle(PawlyColors.primary)
                }
            }
            Text(statusLabel(entry.status))
                .font(.caption2.weight(.bold))
                .foregroundStyle(entry.status == "VENCIDO" ? .red : PawlyColors
                    .primary)
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected ? PawlyColors.mint : PawlyColors.canvas,
            in: RoundedRectangle(cornerRadius: 13)
        )
    }
    @ViewBuilder private func healthDetail(_ entry: PawlyPassportEntry) -> some View {
        Text(verbatim: entry.title).font(.headline).accessibilityIdentifier("health.detail.title")
        if !entry.detail.isEmpty { Text(verbatim: entry.detail) }
        if !entry.nextDoseDate.isEmpty { Label("Próxima dosis: \(entry.nextDoseDate)", systemImage: "calendar") }
        let fields = [entry.clinic, entry.product, entry.dose, entry.frequency]
        ForEach(fields.indices, id: \.self) { i in
            let value = fields[i]
            if !value.isEmpty { Text(verbatim: value) }
        }
        if computedPassportStatus(entry) != "REALIZADO" {
            Button("Marcar como realizado") {
                Task { do {
                    var done = entry
                    done.status = "REALIZADO"
                    done.nextDoseDate = ""
                    done.reminderEnabled = false
                    try await savePassportEntry(done)
                    dueDetail = nil
                } catch {
                    self.error = PawlyServiceMessage.key(for: error)
                    dueDetail = nil
                } }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if pets.pets.isEmpty {
                    PawlyEmptyState(
                        icon: "cross.case",
                        title: "Añade a tu mascota",
                        detail: "Su pasaporte sanitario y sus rutinas aparecerán aquí."
                    )
                } else {
                    PawlyListDetail(identifier: "health") { wide in
                        let activeID = wide ? highlighted?.id : nil
                        List {
                            if loading { ProgressView() }
                            Section {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Pasaporte sanitario").font(.headline)
                                        Text("Vacunas, tratamientos, visitas y datos importantes").font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()

                                }
                                PawlyPersistentDisclosureGroup(
                                    title: "Historial", subtitle: "\(passport.count) registros",
                                    icon: "list.bullet.rectangle",
                                    storageKey: sectionKey("history"), defaultExpanded: true,
                                    onAdd: { selectedType = nil
                                        showEntry = true
                                    }
                                ) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 7) {
                                                ForEach(historyCategories, id: \.self) { category in
                                                    Button { historyCategory = category } label: {
                                                        Text(LocalizedStringKey(category))
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(historyCategory == category ? .white :
                                                                PawlyColors.primary)
                                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                                            .background(
                                                                historyCategory == category ? PawlyColors
                                                                    .accentFill : PawlyColors.mint,
                                                                in: Capsule()
                                                            )
                                                    }.buttonStyle(.plain)
                                                }
                                            }
                                        }
                                        if filteredPassport.isEmpty && !loading && error == nil {
                                            Text(passport
                                                .isEmpty ?
                                                "Todavía no hay registros. Añade la primera vacuna, revisión o tratamiento." :
                                                "No hay registros de esta categoría.")
                                                .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 5)
                                        } else {
                                            ForEach(filteredPassport) { entry in
                                                Group {
                                                    if wide {
                                                        Button { highlightedID = entry.id } label: {
                                                            passportCard(
                                                                entry,
                                                                compact: true,
                                                                selected: activeID == entry.id
                                                            )
                                                        }
                                                        .buttonStyle(.borderless)
                                                        .accessibilityIdentifier("health.select." + entry.id)
                                                        .accessibilityAddTraits(activeID == entry
                                                            .id ? .isSelected : [])
                                                    } else { passportCard(entry, compact: false) }
                                                }
                                                .swipeActions {
                                                    Button(role: .destructive) { removeEntry(entry) } label: { Label(
                                                        "Eliminar",
                                                        systemImage: "trash"
                                                    ) }
                                                }
                                            }
                                        }
                                    }
                                }.id(sectionKey("history"))
                            }

                            Section {
                                PawlyPersistentDisclosureGroup(
                                    title: "Próximas actuaciones",
                                    subtitle: "\(upcomingEntries.count) fechas y cuidados previstos",
                                    icon: "calendar.badge.clock", storageKey: sectionKey("upcoming"),
                                    defaultExpanded: true,
                                    onAdd: { selectedType = "Revisión"
                                        showEntry = true
                                    }
                                ) {
                                    if upcomingEntries.isEmpty && !loading && error == nil {
                                        Text("No hay próximas actuaciones registradas.")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    } else {
                                        ForEach(upcomingEntries) { entry in
                                            Button {
                                                if wide { historyCategory = "Todos"
                                                    highlightedID = entry.id
                                                } else { dueDetail = entry }
                                            } label: { HStack(alignment: .top, spacing: 10) {
                                                Image(systemName: "calendar").foregroundStyle(PawlyColors.primary)
                                                    .frame(width: 22)
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(entry.title).font(.subheadline.weight(.semibold))
                                                    Text(
                                                        "\(Text(LocalizedStringKey(entry.type))) · \(entry.nextDoseDate.isEmpty ? entry.date : entry.nextDoseDate)"
                                                    )
                                                    .font(.caption).foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                Text(statusLabel(computedPassportStatus(entry)))
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(computedPassportStatus(entry) == "VENCIDO" ? .red :
                                                        PawlyColors.primary)
                                            }
                                            .contentShape(Rectangle())
                                            }.buttonStyle(.borderless)
                                        }
                                    }
                                }.id(sectionKey("upcoming"))
                            }

                            Section {
                                PawlyPersistentDisclosureGroup(
                                    title: "Ficha de emergencia",
                                    subtitle: "\(emergencyEntries.count) datos importantes",
                                    icon: "cross.case.fill", storageKey: sectionKey("emergency"), defaultExpanded: true,
                                    onAdd: { selectedType = "Contacto de emergencia"
                                        showEntry = true
                                    }
                                ) {
                                    if let pet = pets.selectedPet {
                                        HStack {
                                            if let url = URL(string: pet.photoURL), !pet.photoURL.isEmpty {
                                                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
                                                    PawlyAvatarPlaceholder()
                                                }
                                                .frame(width: 48, height: 48).clipShape(Circle()).pawlyPhoto(url)
                                            }
                                            VStack(alignment: .leading) { Text(verbatim: pet.name).font(.headline)
                                                Text(verbatim: [pet.breed, pet.age].filter { !$0.isEmpty }
                                                    .joined(separator: " · ")).font(.caption)
                                            }
                                        }
                                        if let kg = weightEntries.first?.1 { LabeledContent(
                                            "Peso",
                                            value: Measurement(value: kg, unit: UnitMass.kilograms).formatted()
                                        ) }
                                    }
                                    if emergencyEntries.isEmpty && !loading && error == nil {
                                        Text(
                                            "Añade microchip, alergias, seguro y veterinario habitual para tener los datos importantes a mano."
                                        )
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    } else {
                                        ForEach(emergencyEntries) { entry in
                                            LabeledContent(
                                                LocalizedStringKey(entry.type),
                                                value: entry.detail.isEmpty ? entry.title : entry.detail
                                            )
                                        }
                                    }
                                    ShareLink(item: emergencyShareText) {
                                        Label("Compartir ficha", systemImage: "square.and.arrow.up")
                                    }
                                }.id(sectionKey("emergency"))
                            }

                            if !weightEntries.isEmpty {
                                Section {
                                    PawlyPersistentDisclosureGroup(
                                        title: "Evolución del peso",
                                        subtitle: "Últimas \(min(6, weightEntries.count)) mediciones · \(weightEntries.count) en total",
                                        icon: "chart.bar.fill", storageKey: sectionKey("weight"), defaultExpanded: true,
                                        onAdd: { selectedType = "Peso"
                                            showEntry = true
                                        }
                                    ) {
                                        let chartPoints = Array(weightEntries.prefix(6).reversed())
                                        Group {
                                            HStack(alignment: .bottom, spacing: 3) {
                                                ForEach(Array(chartPoints.enumerated()), id: \.offset) { pair in
                                                    let index = pair.offset
                                                    let point = pair.element
                                                    VStack(spacing: 5) {
                                                        Text(point.1, format: .number.precision(.fractionLength(1)))
                                                            .font(.caption.weight(.bold))
                                                            .foregroundStyle(PawlyColors.ink)
                                                        Capsule()
                                                            .fill(index == chartPoints.count - 1 ? PawlyColors
                                                                .primary : PawlyColors.primary.opacity(0.38))
                                                            .frame(
                                                                width: 25,
                                                                height: max(18, CGFloat(point.1 / maximumWeight * 72))
                                                            )
                                                        Text(String(point.0.date.suffix(5))).font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                    }.frame(maxWidth: .infinity)
                                                }
                                            }.padding(.vertical, 6)
                                        }
                                        if let latest = weightEntries.first {
                                            Text(
                                                "Último peso: \(latest.1.formatted(.number.precision(.fractionLength(1)).locale(locale))) kg"
                                            )
                                            .font(.subheadline.weight(.semibold)).foregroundStyle(PawlyColors.primary)
                                        }
                                        Text(
                                            "La gráfica utiliza únicamente registros de tipo Peso con fecha y valor numérico."
                                        )
                                        .font(.caption2).foregroundStyle(.secondary)
                                    }.id(sectionKey("weight"))
                                }
                            }

                            Section {
                                PawlyPersistentDisclosureGroup(
                                    title: "Historial de cuidados",
                                    subtitle: "Paseos, alimentación, medicación y otras acciones",
                                    icon: "list.bullet.clipboard", storageKey: sectionKey("careLogs"),
                                    defaultExpanded: false, onAdd: { careFormPet = pets.selectedPet }
                                ) {
                                    NavigationLink { PawlyCareLogsView() } label: {
                                        Label("Ver historial de cuidados", systemImage: "clock.arrow.circlepath")
                                    }
                                }.id(sectionKey("careLogs"))
                            }

                            Section {
                                PawlyPersistentDisclosureGroup(
                                    title: "Rutinas de cuidado", subtitle: "\(tasks.count) rutinas configuradas",
                                    icon: "checklist", storageKey: sectionKey("routines"), defaultExpanded: true,
                                    onAdd: { showTask = true }
                                ) {
                                    if tasks.isEmpty && !loading && error == nil {
                                        Text("Añade alimentación, paseos, medicación o revisiones.")
                                            .foregroundStyle(.secondary)
                                    } else {
                                        ForEach(tasks) { task in
                                            HStack(spacing: 10) {
                                                Button { toggle(task) } label: {
                                                    Image(systemName: task
                                                        .completed ? "checkmark.circle.fill" : "circle")
                                                        .foregroundStyle(PawlyColors.primary)
                                                }.buttonStyle(.plain)
                                                    .accessibilityLabel(Text(verbatim: task.title))
                                                    .accessibilityValue(task
                                                        .completed ? Text("Completada") : Text("Pendiente"))
                                                    .accessibilityHint(task
                                                        .completed ? Text("ax.undoCare") :
                                                        Text("Marcar como realizada"))
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(task.title).strikethrough(task.completed)
                                                    Text([
                                                        PawlyLanguage.text(task.frequency, language: locale.identifier),
                                                        task.responsible
                                                    ].filter { !$0.isEmpty }.joined(separator: " · "))
                                                        .font(.caption).foregroundStyle(.secondary)
                                                }
                                            }.swipeActions {
                                                Button(role: .destructive) { removeTask(task) } label: { Label(
                                                    "Eliminar",
                                                    systemImage: "trash"
                                                ) }
                                            }
                                        }
                                    }
                                }.id(sectionKey("routines"))
                            }
                            if let error {
                                Section {
                                    Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red)
                                    Button("Reintentar") { Task {
                                        await load()
                                    } }
                                }
                            }
                        }.refreshable { await load() }
                    } detail: {
                        if let entry = highlighted {
                            Text(LocalizedStringKey(entry.type)).font(.caption.bold())
                                .foregroundStyle(PawlyColors.primary)
                            healthDetail(entry)
                            LabeledContent("Fecha", value: entry.date)
                            Text(statusLabel(computedPassportStatus(entry))).font(.subheadline)
                        } else if !loading {
                            Text("Pasaporte sanitario").font(.headline)
                            Text("Vacunas, tratamientos, visitas y datos importantes").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Salud y cuidados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        if exportURL != nil { sharePDF = true } else { exportPDF() }
                    } label: { if exporting { ProgressView() } else { Image(systemName: "square.and.arrow.up") } }
                        .disabled(exporting || !exportReady).accessibilityLabel("Exportar PDF")
                    Button { showShare = true } label: { Label(
                        "Compartir una mascota",
                        systemImage: "person.2.badge.plus"
                    ).labelStyle(.iconOnly) }.accessibilityIdentifier("pet.share")
                }
            }
            .task(id: pets.selectedPetID) {
                historyCategory = "Todos"
                await load()
                if startWithNewEntry { showEntry = true }
            }
            .sheet(isPresented: $showEntry) { PassportEntrySheet(
                initialType: selectedType ?? initialEntryType,
                latestWeight: weightEntries.first?.1
            ) { entry in try await savePassportEntry(entry) }}
            .sheet(isPresented: $sharePDF) { if let exportURL { PawlyFileShareSheet(file: exportURL) } }
            .sheet(item: $careFormPet) { pet in
                PawlyCareLogForm(pet: pet) { _, _ in }
            }
            .sheet(item: $dueDetail) { entry in
                NavigationStack { List {
                    healthDetail(entry)
                }.navigationTitle("Próxima actuación").toolbar { Button("Cerrar") { dueDetail = nil } } }
            }
            .sheet(isPresented: $showTask) { CareTaskSheet { task in try await save(task) }}
            .sheet(isPresented: $showShare) { PetSharingSheet() }
        }
    }

    private func statusLabel(_ status: String) -> LocalizedStringKey {
        switch status {
        case "PENDIENTE": return "Pendiente"
        case "VENCIDO": return "Vencido"
        default: return "Realizado"
        }
    }
    private func exportPDF() {
        guard let pet = pets.selectedPet, exportReady, !exporting else { return }
        let entries = passport, routines = tasks
        exporting = true
        Task {
            defer { exporting = false }
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    try PawlyPDFExporter.create(pet: pet, passport: entries, tasks: routines)
                }.value
                guard pets.selectedPet == pet, exportReady else { return }
                exportURL = file
                sharePDF = true
                error = nil
            } catch {
                self.error = PawlyServiceMessage.key(for: error)
            }
        }
    }
    @MainActor private func load() async {
        loading = true
        defer { loading = false }
        exportReady = false
        exportURL = nil
        guard let pet = pets.selectedPet else { passport = []
            tasks = []
            return
        }
        do {
            async let p = pets.loadPassport(pet)
            async let t = pets.loadTasks(pet)
            let values = try await (p, t)
            guard !Task.isCancelled, pets.selectedPet == pet else { return }
            (passport, tasks) = values
            exportReady = true
            error = nil
        } catch {
            if !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
        }
    }
    private func savePassportEntry(_ entry: PawlyPassportEntry) async throws {
        guard let pet = pets.selectedPet else { throw NSError(
            domain: "Pawly",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Selecciona una mascota."]
        ) }
        do {
            try await pets.savePassport(entry, pet: pet)
            let reminderID = "health-\(pet.id)-\(entry.id)"
            if entry.reminderEnabled,
               let reminderDate = healthReminderDate(nextDoseDate: entry.nextDoseDate, time: entry.reminderTime),
               reminderDate > Date()
            {
                try await PawlyReminderStore.shared.save(PawlyLocalReminder(
                    id: reminderID, title: "Salud · \(entry.title)", petName: pet.name, date: reminderDate,
                    notes: entry.product.isEmpty ? "Próxima dosis o revisión" : entry.product, category: "Veterinario"
                ), pet: pet)
            } else if PawlyReminderStore.shared.items(for: pet).contains(where: { $0.id == reminderID }) {
                try await PawlyReminderStore.shared.remove(id: reminderID, pet: pet)
            }
            await load()
        } catch {
            self.error = PawlyServiceMessage.key(for: error)
            throw error
        }
    }
    private func healthReminderDate(nextDoseDate: String, time: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let day = formatter.date(from: nextDoseDate) else { return nil }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0 ... 23).contains(parts[0]), (0 ... 59).contains(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
    private func save(_ task: [PawlyCareTask]) async throws {
        guard let pet = pets.selectedPet else { return }
        try await pets.saveTasks(task, pet: pet)
        await load()
    }
    private func removeEntry(_ entry: PawlyPassportEntry) {
        guard let pet = pets.selectedPet else { return }
        Task {
            do {
                try await pets.deletePassport(entry.id, pet: pet)
                try await PawlyReminderStore.shared.remove(id: "health-\(pet.id)-\(entry.id)", pet: pet)
                await load()
            } catch {
                self.error = PawlyServiceMessage.key(for: error)
            }
        }
    }
    private func removeTask(_ task: PawlyCareTask) {
        guard let pet = pets.selectedPet else { return }
        Task { do {
            try await pets.deleteTask(task.id, pet: pet)
            await load()
        } catch {
            self.error = PawlyServiceMessage.key(for: error)
        } }
    }
    private func toggle(_ task: PawlyCareTask) {
        guard let pet = pets.selectedPet else { return }
        Task {
            var updated = task
            let dayFormatter = DateFormatter()
            dayFormatter.locale = Locale(identifier: "en_US_POSIX")
            dayFormatter.timeZone = Calendar.current.timeZone
            dayFormatter.dateFormat = "yyyy-MM-dd"
            updated
                .completed = !(task
                    .completed &&
                    (task.frequency == "Puntual" || task.completedOn == dayFormatter.string(from: Date())))
            do {
                try await pets.setRoutine(
                    task,
                    completed: updated.completed,
                    day: dayFormatter.string(from: Date()),
                    pet: pet
                )
                await load()
            }
            catch {
                self.error = PawlyServiceMessage.key(for: error)
            }
        }
    }
    private var weightEntries: [(PawlyPassportEntry, Double)] {
        passport.filter { $0.type.localizedCaseInsensitiveContains("peso") }.compactMap { entry in
            guard let value = PawlyWeight.kilograms(title: entry.title, detail: entry.detail) else { return nil }
            return (entry, value)
        }.sorted {
            if $0.0.date == $1.0.date { return $0.0.createdAtOrder > $1.0.createdAtOrder }
            return $0.0.date > $1.0.date
        }.prefix(8).map { $0 }
    }
    private var maximumWeight: Double { weightEntries.map { $0.1 }.max() ?? 1 }
}
