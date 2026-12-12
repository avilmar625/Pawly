import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct CareTaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: ([PawlyCareTask]) async throws -> Void
    @State private var title = ""
    @State private var responsible = ""
    @State private var frequency = "Diaria"
    @State private var dose = ""
    @State private var times = [Date()]
    @State private var start = Date()
    @State private var saving = false
    @State private var saveError: String?
    @State private var action = "Otro"
    @State private var selectedDays: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    private let actions = ["Paseo", "Comida", "Medicación", "Higiene", "Otro"]
    @Environment(\.calendar) private var calendar

    var body: some View {
        NavigationStack {
            Form {
                Section("Rutina") {
                    TextField("Tarea", text: $title)
                    TextField("Responsable", text: $responsible)
                    Picker("Tipo de cuidado", selection: $action) {
                        ForEach(actions, id: \.self) { Text(LocalizedStringKey($0)) }
                    }
                    Picker("Frecuencia", selection: $frequency) {
                        ForEach(
                            ["Diaria", "Semanal", "Mensual", "Cada 3 meses", "Cada 6 meses", "Anual",
                             "Cuando sea necesario"],
                            id: \.self
                        ) { Text(LocalizedStringKey($0)) }
                    }
                    if frequency == "Semanal" {
                        HStack(spacing: 5) {
                            ForEach(1 ... 7, id: \.self) { day in
                                Button {
                                    if selectedDays.contains(day) { selectedDays.remove(day) }
                                    else { selectedDays.insert(day) }
                                } label: {
                                    Text(verbatim: calendar.veryShortStandaloneWeekdaySymbols[day % 7])
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            selectedDays.contains(day) ? PawlyColors.accentFill : PawlyColors.mint,
                                            in: Circle()
                                        )
                                        .foregroundStyle(selectedDays.contains(day) ? .white : PawlyColors.ink)
                                }.buttonStyle(.plain)
                                    .accessibilityLabel(Text(verbatim: calendar.standaloneWeekdaySymbols[day % 7]))
                                    .accessibilityAddTraits(selectedDays.contains(day) ? .isSelected : [])
                            }
                        }
                        Text("Selecciona los días de la semana.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Detalles") {
                    TextField("Dosis o indicaciones (opcional)", text: $dose)
                    DatePicker("Fecha de inicio", selection: $start, displayedComponents: .date)
                    ForEach(times.indices, id: \.self) { i in
                        HStack {
                            DatePicker("Hora", selection: $times[i], displayedComponents: .hourAndMinute)
                            if times.count > 1 { Button(role: .destructive) { times.remove(at: i) } label: { Label(
                                "ax.removeTime",
                                systemImage: "minus.circle"
                            ).labelStyle(.iconOnly) }.accessibilityValue(Text(times[i], style: .time)) }
                        }
                    }
                    Button("Añadir hora") { times.append(calendar.date(
                        byAdding: .hour,
                        value: 1,
                        to: times.last ?? Date()
                    ) ?? Date()) }.disabled(times.count >= 24)
                    if let saveError { Text(LocalizedStringKey(saveError)).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Nueva rutina")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        Task {
                            guard !saving else { return }
                            saving = true
                            defer { saving = false }
                            let formatter = DateFormatter()
                            formatter.locale = Locale(identifier: "en_US_POSIX")
                            formatter.dateFormat = "yyyy-MM-dd"
                            let first = formatter.string(from: start)
                            formatter.dateFormat = "HH:mm"
                            let hours = Set(times.map { formatter.string(from: $0) }).sorted()
                            do {
                                try await onSave(hours.map { hour in PawlyCareTask(
                                    id: UUID().uuidString,
                                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                    responsible: responsible.trimmingCharacters(in: .whitespacesAndNewlines),
                                    frequency: frequency,
                                    completed: false,
                                    dose: dose.trimmingCharacters(in: .whitespacesAndNewlines),
                                    time: hour,
                                    completedOn: "",
                                    action: action,
                                    daysOfWeek: frequency == "Semanal" ? selectedDays.sorted() : nil, startDay: first
                                ) })
                            } catch {
                                saveError = PawlyServiceMessage.key(for: error)
                                return
                            }
                            dismiss()
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || dose
                        .count > 80 || saving || (frequency == "Semanal" && selectedDays.isEmpty))
                }
            }
        }
    }
}
