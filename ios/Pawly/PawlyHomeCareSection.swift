import SwiftUI
import FirebaseAuth
import PhotosUI

private struct PawlyHomeUpcomingItem: Identifiable {
    let id: String
    let detail: String
    let title: String
    let category: String
    let date: Date
}

struct PawlyHomeCareSection: View {
    @EnvironmentObject private var session: PawlySession
    @State private var verificationError: String?
    private var needsVerification: Bool {
        notices.contains(PawlyStoreError.verifyEmail.localizedDescription)
    }

    @EnvironmentObject private var pets: PawlyPetStore
    @StateObject private var reminders = PawlyReminderStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var progressSize: CGFloat = 29
    let pet: PawlyPet

    private var actionLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var activeDay = Date()
    @State private var loadRetry = 0
    @State private var logError: String?
    @State private var routineError: String?
    private var requestID: String { scope + "." + String(loadRetry) }
    private var notices: [String] {
        var seen = Set<String>()
        return [routineError, logError, readError, writeError].compactMap { $0 }.filter { seen.insert($0).inserted }
    }
    @State private var tasks: [PawlyCareTask] = []
    @State private var passport: [PawlyPassportEntry] = []
    @State private var diaryEntries: [PawlyDiaryEntry] = []
    @State private var careLogs: [PawlyCareLogEntry] = []
    @State private var isLoading = true
    @State private var pendingTaskIDs: Set<String> = []
    @State private var confirmationTask: PawlyCareTask?
    @State private var duplicateMedicationLog: PawlyCareLogEntry?
    @State private var selectedUpcoming: PawlyHomeUpcomingItem?
    @State private var showWeightEntry = false
    @State private var showDiary = false
    @State private var addRoutine = false
    @State private var showQuickCareLog = false
    @State private var quickCareAction = "Paseo"
    @State private var readError: String?
    @State private var writeError: String?

    private var scope: String {
        "\(Auth.auth().currentUser?.uid ?? "guest").\(pet.ownerUID ?? "owner").\(pet.id)"
    }
    private var latestWeight: Double? {
        let sorted = passport.filter { $0.type.localizedCaseInsensitiveContains("peso") }.sorted {
            $0.date == $1.date ? $0.createdAtOrder > $1.createdAtOrder : $0.date > $1.date
        }
        for entry in sorted {
            if let value = PawlyWeight.kilograms(title: entry.title, detail: entry.detail) { return value }
        }
        return nil
    }
    private var today: Date { Calendar.current.startOfDay(for: Date()) }
    private var todayKey: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
    private var dueTasks: [PawlyCareTask] {
        tasks.filter {
            isDueToday($0) && ($0.frequency != "Puntual" || !$0.completed || $0.completedOn == todayKey)
        }.sorted {
            let firstTime = $0.time.isEmpty ? "99:99" : $0.time
            let secondTime = $1.time.isEmpty ? "99:99" : $1.time
            return firstTime == secondTime ? $0.title
                .localizedCaseInsensitiveCompare($1.title) == .orderedAscending : firstTime < secondTime
        }
    }
    private var completedCount: Int { dueTasks.filter(isCompleteToday).count }
    private var progress: Double {
        guard !dueTasks.isEmpty else { return 0 }
        return Double(completedCount) / Double(dueTasks.count)
    }
    private var nextUpcoming: PawlyHomeUpcomingItem? {
        var candidates: [PawlyHomeUpcomingItem] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        for entry in passport where !entry.type.localizedCaseInsensitiveContains("peso") {
            guard let date = formatter.date(from: entry.nextDoseDate.isEmpty ? entry.date : entry.nextDoseDate),
                  Calendar.current.startOfDay(for: date) >= today else { continue }
            candidates.append(PawlyHomeUpcomingItem(
                id: "passport-" + entry.id,
                detail: [entry.detail, entry.product, entry.dose, entry.clinic].filter { !$0.isEmpty }
                    .joined(separator: "\n"),
                title: entry.title.isEmpty ? entry.type : entry.title,
                category: entry.type,
                date: date
            ))
        }
        for reminder in reminders.items(for: pet) {
            guard let next = PawlyNotificationSchedule.next(reminder, after: Date(), calendar: .current)
            else { continue }
            candidates.append(PawlyHomeUpcomingItem(
                id: "reminder-" + reminder.id, detail: reminder.notes,
                title: reminder.title,
                category: reminder.category,
                date: next
            ))
        }
        return candidates.min { $0.date < $1.date }
    }
    private var anniversaryEntry: PawlyDiaryEntry? {
        let calendar = Calendar.current
        return diaryEntries
            .filter { entry in
                guard let date = entry.date ?? entry.updatedAt else { return false }
                return date < today &&
                    calendar.component(.month, from: date) == calendar.component(.month, from: today) &&
                    calendar.component(.day, from: date) == calendar.component(.day, from: today)
            }
            .max { left, right in
                (left.date ?? left.updatedAt ?? .distantPast) < (right.date ?? right.updatedAt ?? .distantPast)
            }
    }

    @State private var selectedRoutineID: String?
    private var selectedRoutine: PawlyCareTask? {
        dueTasks.first { $0.id == selectedRoutineID } ?? dueTasks.first
    }

    private func routineSelection(_ task: PawlyCareTask) -> some View {
        let selected = selectedRoutine?.id == task.id
        return Button {
            selectedRoutineID = task.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: task.title).font(.headline)
                    if !task.time.isEmpty { Text(verbatim: task.time).font(.subheadline) }
                }
                Spacer()
                if isCompleteToday(task) {
                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("Completada")
                }
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? PawlyColors.mint : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("home.select." + task.id)
    }

    private func routineDetails(_ task: PawlyCareTask) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: task.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home.detail.title")
            if !task.time.isEmpty { LabeledContent("Hora", value: task.time) }
            if !task.dose.isEmpty { LabeledContent("Dosis", value: task.dose) }
            if !task.responsible.isEmpty { LabeledContent("Responsable", value: task.responsible) }
            LabeledContent("Frecuencia") { Text(LocalizedStringKey(task.frequency)) }
            Divider()
            taskRow(task, compact: true)
        }
        .padding(16)
        .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    var body: some View {
        PawlyDayColumns(identifier: "home", spacing: 20) { wide in
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("Hoy para \(pet.name)", systemImage: "pawprint.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    if isLoading { ProgressView().tint(.white) }
                }
                let scoreLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                    AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 6))
                scoreLayout {
                    Text("\(completedCount)/\(dueTasks.count)")
                        .font(.system(size: progressSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("cuidados completados")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                ProgressView(value: progress)
                    .tint(.white)
                    .background(.white.opacity(0.2), in: Capsule())
                Text(progressMessage)
                    .font(.caption)
                    .foregroundStyle(.white)
            }
            .padding(16)
            .background(
                PawlyColors.accentFill,
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )

            actionLayout {
                Button { addRoutine = true } label: { shortcut("Añadir rutina", "plus.circle.fill") }
                NavigationLink { PawlyCalendarView(careOnly: true) } label: { shortcut(
                    "Calendario de cuidados",
                    "calendar"
                ) }.accessibilityIdentifier(typeSize.isAccessibilitySize ? "home.calendar.large" : "home.calendar")
                NavigationLink { PawlyCareLogsView() } label: { shortcut(
                    "Historial de cuidados",
                    "clock.arrow.circlepath"
                ) }
            }.buttonStyle(.plain)
            PawlyPersistentDisclosureGroup(
                title: "Lo de hoy",
                subtitle: dueTasks
                    .isEmpty ? "Rutinas programadas para hoy" : "\(completedCount) de \(dueTasks.count) completadas",
                icon: "checklist",
                storageKey: "pawly.home.\(scope).today",
                defaultExpanded: true
            ) {
                if dueTasks.isEmpty {
                    Text(tasks.isEmpty
                        ? "Usa Añadir rutina para programar el primer cuidado."
                        : "No hay cuidados programados para hoy.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(dueTasks) { task in
                            if wide { routineSelection(task) }
                            else { taskRow(task) }
                            if task.id != dueTasks.last?.id {
                                Divider().padding(.leading, 42)
                            }
                        }
                    }
                }
            }
            .id("pawly.home.\(scope).today")

        } detail: { wide in
            if wide, let selectedRoutine { routineDetails(selectedRoutine) }
            actionLayout {
                quickAction("Paseo", icon: "figure.walk") {
                    quickCareAction = "Paseo"
                    showQuickCareLog = true
                }
                quickAction("Peso", icon: "scalemass") {
                    showWeightEntry = true
                }.disabled(isLoading)
                quickAction("Foto", icon: "camera.fill") {
                    let uid = Auth.auth().currentUser?.uid ?? "guest"
                    UserDefaults.standard.set(true, forKey: "pawly.diary.\(uid).\(pet.id).newMemory")
                    showDiary = true
                }
                quickAction("Comida", icon: "fork.knife") {
                    if let task = dueTasks.first(where: { $0.action == "Comida" }) {
                        requestToggle(task, checked: !isCompleteToday(task))
                    } else {
                        quickCareAction = "Comida"
                        showQuickCareLog = true
                    }
                }
            }

            Group {
                PawlyPersistentDisclosureGroup(title: "Cuidados de hoy", subtitle: "\(pet.name)", icon: "clock",
                                               storageKey: "pawly.home.\(scope).recentCare", defaultExpanded: true)
                {
                    if careLogs.isEmpty {
                        Button { quickCareAction = "Paseo"
                            showQuickCareLog = true
                        } label: {
                            Label("Registrar paseo", systemImage: "figure.walk")
                        }.buttonStyle(.borderless)
                    }
                    ForEach(careLogs) { entry in
                        VStack(alignment: .leading) {
                            HStack { Text(verbatim: entry.taskTitle)
                                Spacer()
                                if let date = entry.occurredAt { Text(date, style: .time).font(.caption) }
                            }
                            PawlyDiaryGallery(photos: entry.photoURLs, videos: [entry.videoURL].filter { !$0.isEmpty })
                        }
                    }
                }
            }
            if let upcoming = nextUpcoming {
                Button { selectedUpcoming = upcoming } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "cross.case.fill")
                            .font(.title3)
                            .foregroundStyle(PawlyColors.primary)
                            .frame(width: 44, height: 44)
                            .background(PawlyColors.raisedSurface, in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("PRÓXIMAMENTE")
                                .font(.caption2.weight(.bold))
                                .tracking(1)
                                .foregroundStyle(PawlyColors.primary)
                            Text(upcoming.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(PawlyColors.ink)
                                .lineLimit(1)
                            let category = Text(LocalizedStringKey(upcoming.category))
                            let date = upcoming.date.formatted(
                                date: .abbreviated, time: upcoming.date == today ? .shortened : .omitted
                            )
                            Text("\(category) · \(date)")
                                .font(.caption)
                                .foregroundStyle(PawlyColors.muted)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(PawlyColors.primary)
                    }
                    .padding(13)
                    .background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let memory = anniversaryEntry {
                Button { showDiary = true } label: {
                    HStack(spacing: 12) {
                        if let firstPhoto = memory.photos.first, let url = URL(string: firstPhoto) {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                PawlyAnniversaryPlaceholder()
                            }
                            .frame(width: 70, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        } else {
                            PawlyAnniversaryPlaceholder()
                                .frame(width: 70, height: 70)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("UN DÍA COMO HOY")
                                .font(.caption2.weight(.bold))
                                .tracking(0.8)
                                .foregroundStyle(PawlyColors.primary)
                            Text(memory.title.isEmpty ? "Un recuerdo especial" : memory.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(PawlyColors.ink)
                                .lineLimit(2)
                            Text((memory.date ?? memory.updatedAt ?? Date()).formatted(
                                date: .abbreviated,
                                time: .omitted
                            ) + " · Diario")
                                .font(.caption)
                                .foregroundStyle(PawlyColors.muted)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(PawlyColors.primary)
                    }
                    .padding(12)
                    .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(PawlyColors.ink.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }

            ForEach(notices, id: \.self) { message in
                Label {
                    Text(LocalizedStringKey(message))
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .font(.callout)
                .foregroundStyle(PawlyColors.ink)
                .accessibilityIdentifier("home.sync.error")
            }
            if needsVerification {
                let sent = session.verificationSentTo != nil && session.verificationSentTo == session.user?.uid
                Button {
                    Task {
                        await verifyEmail(resend: true)
                    }
                } label: {
                    Label("Reenviar correo de verificación", systemImage: "envelope")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(sent || session.verificationInFlight)
                .accessibilityIdentifier("home.sync.resend")
                if session.verificationInFlight {
                    ProgressView()
                } else if let verificationError {
                    Text(LocalizedStringKey(verificationError))
                } else if sent {
                    Text("Correo enviado. Abre el enlace y vuelve a Pawly.")
                        .accessibilityIdentifier("home.sync.sent")
                }
            } else if logError != nil || routineError != nil || readError != nil {
                Button("Reintentar") { loadRetry += 1 }
                    .disabled(isLoading)
                    .accessibilityIdentifier("home.sync.retry")
            }
            PawlyPetLoadNotice()
        }
        .task(id: requestID) {
            do {
                for try await updated in try await pets.taskChanges(pet) {
                    if Task.isCancelled { return }
                    routineError = nil
                    tasks = updated
                }
            } catch {
                if !Task.isCancelled { routineError = PawlyServiceMessage.key(for: error) }
            }
        }
        .task(id: requestID) { await load() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            activeDay = Date()
            if needsVerification { Task {
                await verifyEmail(resend: false)
            } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in activeDay = Date() }
        .task(id: scope + String(Calendar.current.startOfDay(for: activeDay).timeIntervalSince1970) +
            String(loadRetry))
        {
            do {
                guard let interval = Calendar.current.dateInterval(of: .day, for: activeDay) else { return }
                let changes = try await pets.dailyCareChanges(pet, interval: interval)
                for try await rows in changes {
                    guard !Task.isCancelled else { return }
                    careLogs = rows
                    logError = nil
                }
            } catch {
                if !Task.isCancelled { logError = PawlyServiceMessage.key(for: error) }
            }
        }
        .sheet(item: $selectedUpcoming) { item in
            NavigationStack {
                Form {
                    LabeledContent("Mascota", value: pet.name)
                    LabeledContent("Tipo") { Text(LocalizedStringKey(item.category)) }
                    LabeledContent("Fecha") { Text(item.date, format: .dateTime.day().month().year().hour().minute()) }
                    if !item.detail.isEmpty { Text(verbatim: item.detail) }
                }
                .navigationTitle(item.title)
                .toolbar { Button("Cerrar") { selectedUpcoming = nil } }
            }
        }
        .sheet(isPresented: $addRoutine) { CareTaskSheet { task in
            try await pets.saveTasks(task, pet: pet)
            await load()
        } }
        .sheet(isPresented: $showWeightEntry) {
            PassportEntrySheet(initialType: "Peso", latestWeight: latestWeight) { entry in
                try await pets.savePassport(entry, pet: pet)
                await load()
            }
        }
        .sheet(isPresented: $showDiary) { DiaryView(openPhotoPickerOnEnter: true).environmentObject(pets) }
        .sheet(isPresented: $showQuickCareLog) {
            PawlyCareLogForm(pet: pet, initialAction: quickCareAction) { selected, saved in
                guard selected.id == pet.id, selected.ownerUID == pet.ownerUID else { return }
                if !careLogs.contains(where: { $0.id == saved.id }) { careLogs.insert(saved, at: 0) }
                activeDay = Date()
                if logError != nil { loadRetry += 1 }
            }
        }
        .alert(
            "Puede que esta medicación ya se haya administrado",
            isPresented: Binding(
                get: { confirmationTask != nil },
                set: { if !$0 { confirmationTask = nil
                    duplicateMedicationLog = nil
                } }
            )
        ) {
            Button("Registrar igualmente", role: .destructive) {
                if let task = confirmationTask {
                    Task {
                        await update(task, checked: true)
                    }
                }
                confirmationTask = nil
                duplicateMedicationLog = nil
            }
            Button("Cancelar", role: .cancel) {
                confirmationTask = nil
                duplicateMedicationLog = nil
            }
        } message: {
            if let duplicateMedicationLog {
                Text(
                    "\(duplicateMedicationLog.actorName) ya registró esta medicación hoy. Comprueba la pauta antes de duplicar el registro."
                )
            } else {
                Text("Comprueba la pauta antes de duplicar el registro.")
            }
        }
    }

    private func shortcut(_ title: LocalizedStringKey, _ icon: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(PawlyColors.primary)
            Text(title).font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, minHeight: 55).background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 12))
    }

    private func quickAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(.body, design: .default, weight: .semibold))
                    .foregroundStyle(PawlyColors.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(PawlyColors.ink.opacity(0.07)))
                Text(LocalizedStringKey(title))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PawlyColors.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var progressMessage: LocalizedStringKey {
        if dueTasks.isEmpty {
            return tasks.isEmpty ? "Aún no has creado rutinas para hoy." : "No hay cuidados programados para hoy."
        }
        if completedCount == dueTasks.count { return "¡Todo listo! Qué buen equipo." }
        if dueTasks.count - completedCount == 1 { return "Solo queda un cuidado por completar." }
        return "Aún quedan \(dueTasks.count - completedCount) cuidados por completar."
    }

    @ViewBuilder private func taskRow(_ task: PawlyCareTask, compact: Bool = false) -> some View {
        let complete = isCompleteToday(task)
        let clock = Calendar.current.dateComponents([.hour, .minute], from: now)
        let currentTime = String(format: "%02d:%02d", clock.hour ?? 0, clock.minute ?? 0)
        let overdue = !complete && !task.time.isEmpty && task.time < currentTime
        Button {
            requestToggle(task, checked: !complete)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: complete ? "checkmark.circle.fill" : overdue ? "clock.badge.exclamationmark" :
                    "circle")
                    .font(.title3)
                    .foregroundStyle(complete ? Color.green : overdue ? Color.orange : PawlyColors.primary)
                if compact {
                    Text(complete ? "Completada" : overdue ? "Atrasada" : "Pendiente")
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(task.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PawlyColors.ink)
                            .strikethrough(complete)
                        Text(complete ? "Completada" : overdue ? "Atrasada" : "Pendiente").font(.caption2)
                        let detail = [
                            task.responsible.isEmpty ? nil : "Responsable: \(task.responsible)",
                            task.time.isEmpty ? nil : task.time,
                            task.dose.isEmpty ? nil : task.dose
                        ].compactMap { $0 }.joined(separator: " · ")
                        Text(detail.isEmpty ? "\(task.action) · \(task.frequency)" : detail)
                            .font(.caption)
                            .foregroundStyle(PawlyColors.muted)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer()
                if pendingTaskIDs.contains(task.id) { ProgressView() }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(complete ? .isSelected : [])
        .accessibilityHint(complete ? Text("ax.undoCare") : Text("Marcar como realizada"))
        .disabled(pendingTaskIDs.contains(task.id))
    }

    @MainActor private func verifyEmail(resend: Bool) async {
        verificationError = nil
        do {
            guard try await session.checkVerification(resend: resend) else { return }
            writeError = nil
            loadRetry += 1
            let owner = pets.uid
            await pets.loadPets()
            if !Task.isCancelled, owner == pets.uid { pets.startListening() }
        } catch {
            if !Task.isCancelled { verificationError = PawlyServiceMessage.key(for: error) }
        }
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let loadedTasks = pets.loadTasks(pet)
            async let loadedPassport = pets.loadPassport(pet)
            async let loadedDiary = pets.loadDiary(pet)
            tasks = try await loadedTasks
            passport = (try? await loadedPassport) ?? []
            diaryEntries = (try? await loadedDiary) ?? []
            readError = nil
        } catch {
            if !Task.isCancelled { readError = PawlyServiceMessage.key(for: error) }
        }
    }

    private func isDueToday(_ task: PawlyCareTask) -> Bool {
        task.isDue(on: Date(), calendar: .current)
    }

    private func isCompleteToday(_ task: PawlyCareTask) -> Bool {
        if careLogs.contains(where: { $0.id == "routine_" + task.id + "_" + todayKey }) { return true }
        guard task.completed else { return false }
        if task.frequency == "Puntual" { return true }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let completedDate = formatter.date(from: task.completedOn) else { return false }
        if task.frequency == "Semanal", task.daysOfWeek?.isEmpty ?? true {
            var isoCalendar = Calendar(identifier: .iso8601)
            isoCalendar.timeZone = Calendar.current.timeZone
            return isoCalendar.component(.weekOfYear, from: completedDate) == isoCalendar.component(
                .weekOfYear,
                from: today
            ) &&
                isoCalendar.component(.yearForWeekOfYear, from: completedDate) == isoCalendar.component(
                    .yearForWeekOfYear,
                    from: today
                )
        }
        return Calendar.current.isDate(completedDate, inSameDayAs: today)
    }

    private func requestToggle(_ task: PawlyCareTask, checked: Bool) {
        if checked && task.action.localizedCaseInsensitiveCompare("Medicación") == .orderedSame,
           let currentUID = Auth.auth().currentUser?.uid,
           let duplicate = careLogs
               .filter({
                   !$0.actorUID.isEmpty && $0.actorUID != "local" && $0.actorUID != currentUID &&
                       $0.action.localizedCaseInsensitiveCompare("Medicación") == .orderedSame &&
                       $0.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                       .localizedCaseInsensitiveCompare(task.title.trimmingCharacters(in: .whitespacesAndNewlines)) ==
                       .orderedSame
               })
               .filter({ log in
                   guard let date = log.occurredAt else { return false }
                   return Calendar.current.isDate(date, inSameDayAs: Date())
               })
               .max(by: { ($0.occurredAt ?? .distantPast) < ($1.occurredAt ?? .distantPast) })
        {
            duplicateMedicationLog = duplicate
            confirmationTask = task
            return
        }
        Task {
            await update(task, checked: checked)
        }
    }

    @MainActor private func update(_ task: PawlyCareTask, checked: Bool) async {
        guard !pendingTaskIDs.contains(task.id) else { return }
        pendingTaskIDs.insert(task.id)
        defer { pendingTaskIDs.remove(task.id) }
        do {
            writeError = nil
            try await pets.setRoutine(task, completed: checked, day: todayKey, pet: pet)
            await load()
        } catch {
            writeError = PawlyServiceMessage.key(for: error)
        }
    }
}

private struct PawlyAnniversaryPlaceholder: View {
    var body: some View {
        Image(systemName: "pawprint.fill")
            .font(.title2)
            .foregroundStyle(PawlyColors.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PawlyColors.mint)
    }
}
