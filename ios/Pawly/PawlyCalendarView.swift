import SwiftUI

private enum AgendaKind: CaseIterable {
    case reminder, health, care, diary, routine
    var icon: String {
        switch self {
        case .reminder: return "bell.fill"
        case .health: return "cross.case.fill"
        case .care: return "pawprint.fill"
        case .diary: return "book.closed.fill"
        case .routine: return "checklist"
        }
    }
    var title: LocalizedStringKey {
        switch self {
        case .reminder: return "Avisos"
        case .health: return "Salud"
        case .care: return "Cuidados"
        case .diary: return "Diario"
        case .routine: return "Rutinas"
        }
    }
    var tint: Color {
        switch self {
        case .reminder: return .orange
        case .health: return .pink
        case .care: return .blue
        case .diary: return .purple
        case .routine: return PawlyColors.primary
        }
    }
}

private struct AgendaItem: Identifiable {
    let id: String
    let title: String
    let date: Date
    let kind: AgendaKind
    let details: [String]
    var routine: PawlyCareTask? = nil
    var reminder: PawlyLocalReminder? = nil
}

struct PawlyCalendarView: View {
    var careOnly = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var large: Bool { typeSize.isAccessibilitySize }
    private var columns: [GridItem] {
        large ? [GridItem(.adaptive(minimum: 94), spacing: 4)] : Array(
            repeating: GridItem(.flexible(), spacing: 2),
            count: 7
        )
    }
    @EnvironmentObject private var pets: PawlyPetStore
    @ObservedObject private var reminders = PawlyReminderStore.shared
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @AppStorage("pawly.language") private var language = "es"
    @State private var passport: [PawlyPassportEntry] = []
    @State private var tasks: [PawlyCareTask] = []
    @State private var diary: [PawlyDiaryEntry] = []
    @State private var logs: [PawlyCareLogEntry] = []
    @State private var now = Date()
    @State private var day = Date()
    @State private var selected: AgendaItem?
    @State private var addRoutine = false
    @State private var checked = Set<String>()
    @State private var checkScope = ""
    @State private var changing = false
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        Group {
            if let pet = pets.selectedPet {
                let key = dayKey(day)
                let ids = tasks.filter { $0.isDue(on: day, calendar: calendar) }.map(\.id).sorted()
                let scope = [pet.ownerUID ?? "", pet.id, key] + ids
                let cells = monthDays
                let groups = monthItems(days: cells, pet: pet)
                PawlyDayColumns(identifier: "agenda", spacing: 12) { _ in
                    if large {
                        DatePicker("Elegir mes", selection: $day, displayedComponents: .date)
                            .labelsHidden().datePickerStyle(.compact).accessibilityLabel("Elegir mes")
                        HStack {
                            monthButton(-1)
                            monthButton(1)
                            Spacer()
                            calendarActions
                        }.buttonStyle(.borderless)
                    } else {
                        HStack {
                            monthButton(-1)
                            Spacer()
                            DatePicker("Elegir mes", selection: $day, displayedComponents: .date)
                                .labelsHidden().datePickerStyle(.compact)
                            Spacer()
                            monthButton(1)
                            calendarActions
                        }.buttonStyle(.borderless)
                    }
                    LazyVGrid(columns: columns) {
                        if !large {
                            ForEach(0 ..< 7, id: \.self) { offset in
                                Text(calendar
                                    .veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + offset) % 7])
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            let blanks =
                                ((cells.first.map { calendar.component(.weekday, from: $0) } ?? calendar
                                        .firstWeekday) -
                                    calendar.firstWeekday + 7) % 7
                            ForEach(0 ..< blanks, id: \.self) { _ in Color.clear.frame(height: 1) }
                        }
                        ForEach(cells, id: \.self) { date in
                            let events = groups[date] ?? []
                            Button { day = date } label: {
                                VStack(spacing: 3) {
                                    if large { Text(date, format: .dateTime.weekday(.abbreviated)).font(.caption) }
                                    Text(date, format: .dateTime.day())
                                    HStack(spacing: 2) {
                                        ForEach(careOnly ? [.routine] : AgendaKind.allCases, id: \.self) { kind in
                                            if events
                                                .contains(where: { $0.kind == kind })
                                            {
                                                Circle().fill(kind.tint).frame(
                                                    width: 4,
                                                    height: 4
                                                )
                                            }
                                        }
                                    }.frame(height: 5)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    calendar.isDate(date, inSameDayAs: day) ? PawlyColors.mint : .clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(date, format: .dateTime.weekday().month().day()))
                            .accessibilityValue(Text("\(events.count) registros"))
                            .accessibilityIdentifier(large ? "calendar.day.large" : "calendar.day")
                            .accessibilityAddTraits(calendar.isDate(day, inSameDayAs: date) ? .isSelected : [])
                        }
                    }
                    LazyVGrid(columns: large ? columns : Array(
                        repeating: GridItem(.flexible()),
                        count: careOnly ? 1 : AgendaKind.allCases.count
                    )) {
                        ForEach(careOnly ? [.routine] : AgendaKind.allCases, id: \.self) { kind in
                            VStack(spacing: 2) { Image(systemName: kind.icon).foregroundStyle(kind.tint)
                                Text(kind.title).fixedSize(horizontal: false, vertical: true)
                            }.font(.caption2).frame(maxWidth: .infinity)
                        }
                    }
                } detail: { wide in
                    if !wide { Divider() }
                    Text(day, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.headline).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("agenda.day.title")
                    let items = groups[calendar.startOfDay(for: day)] ?? []
                    if loading { ProgressView() }
                    else if items
                        .isEmpty && error ==
                        nil { Text("No hay actividades para este día.").foregroundStyle(.secondary) }
                    ForEach(items) { item in
                        let layout = large ? AnyLayout(VStackLayout(alignment: .leading)) :
                            AnyLayout(HStackLayout())
                        layout {
                            Button { selected = item } label: { HStack { Label(
                                item.title,
                                systemImage: item.kind.icon
                            )
                            Spacer()
                            if item.routine != nil { Text(verbatim: item.routine?.time ?? "").font(.caption) }
                            }.frame(minHeight: 40).contentShape(Rectangle()) }.buttonStyle(.plain)
                            if let task = item.routine {
                                let past = calendar.startOfDay(for: item.date) < calendar.startOfDay(for: Date())
                                let done = checked
                                    .contains("routine_" + task.id + "_" + key) ||
                                    (task.completed && task.completedOn == key)
                                let overdue = past || (!task.time.isEmpty && item.date < now)
                                let status: LocalizedStringKey = done ? "Completada" : overdue ? "Atrasada" : "Pendiente"
                                Button {
                                    changing = true
                                    Task { defer { changing = false }
                                        do {
                                            try await pets.setRoutine(task, completed:!done, day: key, pet: pet)
                                            await load(pet)
                                        }
                                        catch {
                                            self.error = PawlyServiceMessage.key(for: error)
                                        }
                                    }
                                } label: { VStack {
                                    Image(systemName: done ? "checkmark.circle.fill" : overdue ?
                                        "clock.badge.exclamationmark" : "circle")
                                    Text(status).font(.caption2)
                                }.foregroundStyle(done ? Color.green : overdue ? Color.orange : Color.secondary) }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(Text(verbatim: [task.title, task.time]
                                            .filter { !$0.isEmpty }.joined(separator: ", ")))
                                    .accessibilityValue(Text(status))
                                    .accessibilityHint(done ? Text("ax.undoCare") : Text("Marcar como realizada"))
                                    .disabled(changing || checkScope != scope
                                        .joined(separator: "/") || (!past && !calendar.isDateInToday(item.date)))
                            }
                        }
                        if wide {
                            let fields = detailFields(item)
                            if !fields.isEmpty {
                                Text(verbatim: fields.joined(separator: " · ")).font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Divider()
                        }
                    }
                    if careOnly || (wide && !tasks.isEmpty) {
                        Text("Próximas actuaciones").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(
                            (1 ... 7).compactMap { calendar.date(byAdding: .day, value: $0, to: day) },
                            id: \.self
                        ) { next in
                            let scheduled = tasks.filter { $0.isDue(on: next, calendar: calendar) }
                                .sorted { $0.time < $1.time }
                            if !scheduled.isEmpty {
                                Button { day = next } label: {
                                    VStack(alignment: .leading) {
                                        Text(next, format: .dateTime.weekday(.wide).day().month())
                                        Text(verbatim: scheduled
                                            .map {
                                                [$0.time, $0.title].filter { !$0.isEmpty }.joined(separator: " ")
                                            }
                                            .joined(separator: " · ")).font(.caption)
                                    }
                                }
                            }
                        }
                    }
                    if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
                }
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
                .sheet(isPresented: $addRoutine) { CareTaskSheet { task in
                    try await pets.saveTasks(task, pet: pet)
                    await load(pet)
                } }
                .refreshable { await load(pet) }
                .task(id: scope) {
                    checkScope = ""
                    checked = []
                    do {
                        for try await values in try pets.routineChecks(pet: pet, taskIDs: ids, day: key) {
                            guard !Task.isCancelled else { return }
                            checked = values
                            checkScope = scope.joined(separator: "/")
                        }
                    } catch {
                        if !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
                    }
                }
                .task(id: pet) {
                    do {
                        for try await updated in try await pets.taskChanges(pet) {
                            if Task.isCancelled { return }
                            tasks = updated
                        }
                    } catch {
                        if !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
                    }
                }
                .task(id: pet) { await load(pet) }
                .sheet(item: $selected) { item in
                    NavigationStack {
                        Form {
                            LabeledContent("Mascota", value: pet.name)
                            LabeledContent("Fecha") { Text(item.date, format: .dateTime.day().month().year()) }
                            ForEach(Array(item.details.filter { !$0.isEmpty }.enumerated()),
                                    id: \.offset)
                            { _, detail in
                                Text(verbatim: detail)
                            }
                            if let reminder = item.reminder {
                                NavigationLink("Editar") {
                                    PawlyReminderForm(petName: pet.name,
                                                      existing: reminder)
                                    { title, date, notes, rule, category in
                                        var updated = reminder
                                        updated.title = title
                                        updated.date = date
                                        updated.notes = notes
                                        updated.repeatRule = rule
                                        updated.category = category
                                        try await reminders.save(updated, pet: pet)
                                        selected = nil
                                    }
                                }
                                Button("Eliminar recordatorio", role: .destructive) {
                                    Task {
                                        do {
                                            try await reminders.remove(id: reminder.id, pet: pet)
                                            selected = nil
                                        }
                                        catch {
                                            selected = nil
                                            self.error = PawlyServiceMessage.key(for: error)
                                        }
                                    }
                                }
                            }
                        }
                        .navigationTitle(item.title)
                        .toolbar { Button("Cerrar") { selected = nil } }
                    }
                }
            } else { PawlyEmptyState(
                icon: "calendar",
                title: "Añade una mascota",
                detail: "Su calendario de cuidados aparecerá aquí."
            ) }
        }
        .navigationTitle(careOnly ? Text("Calendario de cuidados") : Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)

    }

    private func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    @ViewBuilder private var calendarActions: some View {
        NavigationLink { PawlyRemindersView() } label: {
            Label("Recordatorios", systemImage: "bell.badge").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
        Button { addRoutine = true } label: {
            Label("Añadir rutina", systemImage: "plus.circle").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
    }

    private func detailFields(_ item: AgendaItem) -> [String] {
        let categories = item.kind == .routine ? 2 : 1
        return item.details.enumerated().compactMap { index, text in
            guard !text.isEmpty, text != item.routine?.time else { return nil }
            return index < categories ? PawlyLanguage.text(text, language: language) : text
        }
    }

    private func monthButton(_ step: Int) -> some View {
        Button {
            if let month = calendar.dateInterval(of: .month, for: day)?.start {
                let destination = calendar.date(byAdding: .month, value: step, to: month) ?? day
                day = calendar.isDate(destination, equalTo: Date(), toGranularity: .month) ? Date() : destination
            }
        } label: { Image(systemName: step < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 44) }
            .buttonStyle(.borderless).accessibilityLabel(step < 0 ? "Mes anterior" : "Mes siguiente")
            .accessibilityIdentifier(step < 0 ? "calendar.previousMonth" : "calendar.nextMonth")
    }

    private var monthDays: [Date] {
        guard let month = calendar.dateInterval(of: .month, for: day), let range = calendar.range(
            of: .day,
            in: .month,
            for: day
        ) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month.start) }
    }

    private func monthItems(days: [Date], pet: PawlyPet) -> [Date: [AgendaItem]] {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = calendar.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        var items: [AgendaItem] = []
        for entry in passport {
            let dates = Set([entry.date, entry.nextDoseDate].filter { !$0.isEmpty })
            for raw in dates {
                if let date = parser.date(from: raw) {
                    items.append(AgendaItem(
                        id: "health-\(entry.id)-\(raw)",
                        title: entry.title,
                        date: date,
                        kind: .health,
                        details: [entry.type, entry.detail, entry.product, entry.dose, entry.clinic]
                    ))
                }
            }
        }
        for entry in diary {
            if let date = entry.date ?? entry.updatedAt {
                items.append(AgendaItem(
                    id: "diary-" + entry.id,
                    title: entry.title,
                    date: date,
                    kind: .diary,
                    details: [entry.category, entry.text]
                ))
            }
        }
        for log in logs {
            if let date = log.occurredAt {
                items.append(AgendaItem(id: "care-" + log.id, title: log.taskTitle, date: date, kind: .care,
                                        details: [
                                            log.action,
                                            log.actorName,
                                            log.note,
                                            log.description,
                                            log.walker,
                                            log.mapURL
                                        ]))
            }
        }
        let active = careOnly ? [] : reminders.items(for: pet).filter { !$0.completed }
        for date in days {
            for task in tasks {
                if task.isDue(on: date, calendar: calendar) {
                    let hm = task.time.split(separator: ":").compactMap { Int($0) }
                    let time = hm.count == 2 ? calendar
                        .date(bySettingHour: hm[0], minute: hm[1], second: 0, of: date) ?? date : date
                    items.append(AgendaItem(id: "task-" + task.id, title: task.title, date: time, kind: .routine,
                                            details: [
                                                task.action,
                                                task.frequency,
                                                task.time,
                                                task.responsible,
                                                task.dose
                                            ], routine: task))
                }
            }
            for item in active where PawlyAgendaCache.occurs(item, on: date, calendar: calendar) {
                let time = calendar.dateComponents([.hour, .minute], from: item.date)
                let start = calendar
                    .date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: date) ?? date
                items.append(AgendaItem(id: "alarm-" + item.id, title: item.title, date: start, kind: .reminder,
                                        details: [
                                            item.category,
                                            item.notes,
                                            start.formatted(.dateTime.hour().minute().locale(locale)),
                                            item.repeatRule
                                        ], reminder: item))
            }
        }
        return Dictionary(grouping: items.sorted { $0.date < $1.date }, by: { calendar.startOfDay(for: $0.date) })
    }

    @MainActor private func load(_ pet: PawlyPet) async {
        loading = true
        defer { loading = false }
        do {
            if careOnly {
                error = nil
                return
            }
            let loadedPassport = try await pets.loadPassport(pet)
            try Task.checkCancellation()
            let loadedDiary = try await pets.loadDiary(pet)
            try Task.checkCancellation()
            let loadedLogs = try await pets.loadCareLogs(pet, limit: 100)
            guard !Task.isCancelled, pets.selectedPet == pet else { return }
            passport = loadedPassport
            diary = loadedDiary
            logs = loadedLogs
            error = nil
        } catch {
            if !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
        }
    }
}
