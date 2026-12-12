import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PassportEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (PawlyPassportEntry) async throws -> Void
    @State private var title = ""
    @State private var type: String

    @State private var weight: Double
    @State private var saving = false
    @State private var saveError: String?
    @State private var recordID = UUID().uuidString
    private let fixedWeight: Bool

    init(
        initialType: String? = nil,
        latestWeight: Double? = nil,
        onSave: @escaping (PawlyPassportEntry) async throws -> Void
    ) {
        self.onSave = onSave
        fixedWeight = initialType == "Peso"
        _weight = State(initialValue: latestWeight ?? 10)
        _type = State(initialValue: initialType ?? "Vacuna")
    }
    @State private var detail = ""
    @State private var product = ""
    @State private var dose = ""
    @State private var frequency = ""
    @State private var clinic = ""
    @State private var nextDose = Calendar.current.date(byAdding: .month, value: 12, to: Date()) ?? Date()
    @State private var date = Date()
    @State private var status = "REALIZADO"
    @State private var reminderEnabled = false
    @State private var reminderTime = Calendar.current.date(from: DateComponents(hour: 9, minute: 0)) ?? Date()
    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
    private var timeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(type == "Peso" ? "Peso" : "Registro sanitario") {
                    if !fixedWeight {
                        Picker("Tipo", selection: $type) { ForEach(
                            ["Vacuna", "Desparasitación", "Medicación", "Visita veterinaria", "Revisión", "Tratamiento",
                             "Alergia", "Enfermedad", "Intervención", "Peso", "Microchip", "Seguro",
                             "Veterinario habitual",
                             "Contacto de emergencia", "Otro"],
                            id: \.self
                        ) { Text(LocalizedStringKey($0)) }}
                    }
                    if type == "Peso" {
                        HStack(spacing: 20) {
                            Button { weight = max(0.1, (weight * 10 - 1).rounded() / 10) } label: {
                                Image(systemName: "minus.circle.fill").font(.largeTitle)
                            }.buttonStyle(.borderless).accessibilityLabel("Reducir peso")
                            Spacer()
                            VStack {
                                Text(weight, format: .number.precision(.fractionLength(1))).font(.system(
                                    size: 36,
                                    weight: .bold,
                                    design: .rounded
                                )).monospacedDigit()
                                Text("kg").font(.caption)
                            }
                            Spacer()
                            Button { weight = min(150, (weight * 10 + 1).rounded() / 10) } label: {
                                Image(systemName: "plus.circle.fill").font(.largeTitle)
                            }.buttonStyle(.borderless).accessibilityLabel("Aumentar peso")
                        }.foregroundStyle(PawlyColors.primary)
                        TextField("Peso en kg", value: $weight, format: .number).keyboardType(.decimalPad)
                        Slider(value: $weight, in: 0.1 ... 150, step: 0.1)
                            .accessibilityLabel("Peso en kg")
                            .accessibilityValue(Text(weight, format: .number.precision(.fractionLength(1))))
                    } else {
                        TextField("Título", text: $title)
                    }
                    DatePicker("Fecha del registro", selection: $date, displayedComponents: .date)
                    if type != "Peso" {
                        Picker("Estado", selection: $status) {
                            Text("Pendiente").tag("PENDIENTE")
                            Text("Realizado").tag("REALIZADO")
                            Text("Vencido").tag("VENCIDO")
                        }
                    }
                    TextField("Detalles", text: $detail, axis: .vertical).lineLimit(3 ... 5)
                }
                if type != "Peso" {
                    Section("Tratamiento y clínica") {
                        TextField("Producto o vacuna", text: $product)
                        TextField("Dosis", text: $dose)
                        TextField("Frecuencia o pauta", text: $frequency)
                        TextField("Clínica veterinaria", text: $clinic)
                    }
                    Section("Próxima dosis o revisión") {
                        DatePicker("Próxima fecha", selection: $nextDose, displayedComponents: .date)
                        Toggle("Recordarme", isOn: $reminderEnabled)
                        if reminderEnabled {
                            DatePicker("Hora del aviso", selection: $reminderTime, displayedComponents: .hourAndMinute)
                        }
                    }
                }
                if let saveError { Text(saveError).foregroundStyle(.red) }
            }
            .navigationTitle(type == "Peso" ? "Registrar peso" : "Nuevo registro")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Guardando…" : "Guardar") {
                        Task {
                            saving = true
                            defer { saving = false }
                            do {
                                try await onSave(PawlyPassportEntry(
                                    id: recordID, type: type,
                                    title: type == "Peso" ? String(format: "%.1f kg", weight) : title
                                        .trimmingCharacters(in: .whitespacesAndNewlines),
                                    detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                                    date: dateFormatter.string(from: date),
                                    product: String(product.prefix(120)), dose: String(dose.prefix(120)),
                                    frequency: String(frequency.prefix(120)), clinic: String(clinic.prefix(120)),
                                    nextDoseDate: type == "Peso" ? "" : dateFormatter.string(from: nextDose),
                                    status: type == "Peso" ? "REALIZADO" : status,
                                    reminderEnabled: type != "Peso" && reminderEnabled,
                                    reminderTime: timeFormatter.string(from: reminderTime)
                                ))
                                dismiss()
                            } catch {
                                saveError = PawlyServiceMessage.key(for: error)
                            }
                        }
                    }
                    .disabled(saving ||
                        (type == "Peso" ? !((0.1 ... 150).contains(weight)) : title.trimmingCharacters(in: .whitespaces)
                            .isEmpty))
                }
            }
        }
    }
}
