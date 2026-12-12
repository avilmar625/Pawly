import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyLostPetView: View {
    @EnvironmentObject private var session: PawlySession
    @EnvironmentObject private var pets: PawlyPetStore
    @StateObject private var community = PawlyCommunityStore()
    @StateObject private var locationProvider = PawlyLocationProvider()
    @State private var name = ""
    @State private var breed = ""
    @State private var area = ""
    @State private var lastSeen = ""
    @State private var contact = ""
    @State private var details = ""
    @StateObject private var attachment = PawlyAttachmentDraft(maximumDuration: 60)
    @State private var published = false
    @State private var busy = false
    @State private var choosingArea = false
    @State private var locatedAddress = ""
    @State private var savingSubscription = false
    @State private var status: String?
    @State private var error: String?
    @State private var receiveNearbyAlerts = false
    @State private var alertRadius = 10
    @State private var subscriptionLocation: CLLocationCoordinate2D?
    @State private var lostLocation: CLLocationCoordinate2D?
    @State private var confirmedZone: PawlyLostPetSubscription?
    @State private var town = ""
    @State private var subscriptionError: String?
    @State private var subscriptionSaved = false
    @State private var posterImage: UIImage?
    @State private var posterURL: URL?
    @State private var showingPosterActions = false
    @State private var generatingPoster = false
    @State private var includeContact = false
    @Environment(\.locale) private var posterLocale
    @Environment(\.dismiss) private var dismiss
    private var posterPreferenceKey: String { "pawly.lostPet.\(session.user?.uid ?? "guest").alertsExpanded" }

    var body: some View {
        NavigationStack {
            Form {
                Section("Datos del aviso") {
                    if let pet = pets.selectedPet {
                        Button(pet.name) { name = pet.name
                            breed = pet.breed
                            details = pet.description
                        }.foregroundStyle(PawlyColors.primary)
                    }
                    TextField("Nombre de la mascota", text: $name)
                    TextField("Especie o raza (opcional)", text: $breed)
                    TextField("Zona donde se perdió", text: $area)
                    TextField("Cuándo se vio por última vez", text: $lastSeen)
                    TextField("Teléfono o contacto (opcional)", text: $contact).keyboardType(.phonePad)
                    if !contact
                        .isEmpty { Toggle("Compartir el contacto en el cartel y el aviso", isOn: $includeContact) }
                    TextField("Rasgos y otra información útil", text: $details, axis: .vertical).lineLimit(3 ... 7)
                    PawlyAttachmentPicker(draft: attachment)
                    if posterURL != nil {
                        if let posterImage {
                            Image(uiImage: posterImage).resizable().scaledToFit().frame(maxHeight: 260)
                                .accessibilityLabel("Cartel de mascota perdida").pawlyPhoto(posterURL)
                        }
                        Button { showingPosterActions = true } label: {
                            Label("Compartir cartel JPG", systemImage: "square.and.arrow.up")
                        }
                        Button("Volver a crear el cartel") { Task {
                            await generatePoster()
                        } }
                        .disabled(generatingPoster)
                    } else {
                        Button {
                            Task {
                                await generatePoster()
                            }
                        } label: {
                            HStack {
                                if generatingPoster { ProgressView() }
                                Label("Crear cartel para compartir", systemImage: "photo.badge.arrow.down")
                            }
                        }
                        .disabled(generatingPoster || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                            attachment.loading)
                    }
                }
                Section("Ubicación aproximada del aviso") {
                    Text(
                        "La zona del aviso se localiza a partir de la dirección o barrio que escribas. Pawly redondea la posición a una celda de aproximadamente 1 km antes de guardarla."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                    Button { choosingArea = true } label: {
                        Label(
                            lostLocation == nil ? "Localizar la zona del aviso" : "Cambiar ubicación en el mapa",
                            systemImage: "mappin.and.ellipse"
                        )
                    }.accessibilityIdentifier("lost.selectArea")
                        .accessibilityValue(Text(verbatim: lostLocation
                                .map { PawlyMapPoint.label($0, approximate: true) } ?? ""))
                    if let lostLocation {
                        PawlyLostAreaMap(coordinate: lostLocation, name: area).id(PawlyMapPoint.label(
                            lostLocation,
                            approximate: true
                        ))
                    }
                }
                Section {
                    PawlyPersistentDisclosureGroup(
                        title: "Alertas de mascotas perdidas cerca de ti",
                        subtitle: receiveNearbyAlerts ? "Activadas · radio de \(alertRadius) km" : "Desactivadas",
                        icon: "bell.badge",
                        storageKey: posterPreferenceKey,
                        defaultExpanded: false
                    ) {
                        Toggle("Quiero recibir avisos de mi zona", isOn: $receiveNearbyAlerts)
                            .onChange(of: receiveNearbyAlerts) { enabled in
                                subscriptionSaved = false
                                if !enabled { locationProvider.cancel() }
                            }
                        Picker("Radio de recepción", selection: $alertRadius) {
                            ForEach([5, 10, 20, 30, 50, 100], id: \.self) { Text("\($0) km").tag($0) }
                        }.onChange(of: alertRadius) { _ in subscriptionSaved = false }
                        Text(
                            "Solo se enviarán alertas si otra persona también ha activado esta función y el aviso está dentro del radio. Tu posición exacta no se comparte."
                        )
                        .font(.caption).foregroundStyle(.secondary)
                        Button { subscriptionError = nil
                            locationProvider.request()
                        } label: {
                            HStack {
                                if locationProvider.pending || savingSubscription { ProgressView() }
                                Label("Actualizar mi ubicación aproximada", systemImage: "location.circle")
                            }
                        }.disabled(!receiveNearbyAlerts || locationProvider.pending || savingSubscription)
                        if let message = subscriptionError ?? locationProvider
                            .message { Text(LocalizedStringKey(message)).font(.caption) }
                        if let zone = confirmedZone {
                            let coordinate = CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude)
                            LabeledContent(
                                "Zona guardada",
                                value: town.isEmpty ? PawlyMapPoint.label(coordinate, approximate: true) : town
                            )
                            if let date = zone.updatedAt { LabeledContent(
                                "Última actualización",
                                value: date.formatted(date: .abbreviated, time: .shortened)
                            ) }
                        }
                        Button {
                            Task {
                                await saveSubscription()
                            }
                        } label: {
                            HStack {
                                if savingSubscription { ProgressView() }
                                Text(subscriptionSaved ? "Preferencias guardadas" : "Guardar preferencias de alertas")
                            }
                        }.disabled(savingSubscription || (receiveNearbyAlerts && subscriptionLocation == nil))
                    }
                    .id(posterPreferenceKey)
                }
                Section {
                    Button {
                        Task {
                            await publish()
                        }
                    } label: {
                        HStack { Spacer()
                            if busy { ProgressView() }
                            Text(busy ? "Publicando aviso…" : "Publicar aviso en Comunidad")
                            Spacer()
                        }
                    }
                    .disabled(published || attachment.loading || attachment.error != nil || busy || name
                        .trimmingCharacters(in: .whitespaces).isEmpty ||
                        area.trimmingCharacters(in: .whitespaces).isEmpty ||
                        details.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let status {
                    Section { Text(LocalizedStringKey(status)).font(.caption).foregroundStyle(PawlyColors.primary) }
                }
                if let error { Section { Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red) } }
                Section {
                    Text(
                        "El aviso queda publicado en Comunidad. Las notificaciones por proximidad requieren que el servicio Cloudflare esté desplegado y que las personas cercanas hayan dado su consentimiento."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(busy || generatingPoster)
            .buttonStyle(.borderless)
            .navigationTitle("Mascota perdida")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .sheet(isPresented: $showingPosterActions) {
                if let posterImage { PawlyPosterShareSheet(image: posterImage) }
            }
            .onReceive(attachment.$thumbnail) { _ in posterURL = nil }
            .onChange(of: name) { _ in posterURL = nil }
            .onChange(of: breed) { _ in posterURL = nil }
            .sheet(isPresented: $choosingArea) {
                PawlyMapPointPicker(
                    query: area,
                    point: lostLocation,
                    title: "Ubicación aproximada del aviso",
                    approximate: true
                ) { label, point in
                    locatedAddress = label
                    area = label
                    lostLocation = point
                    error = nil
                }
            }
            .onChange(of: area) { value in posterURL = nil
                if value != locatedAddress { lostLocation = nil }
            }
            .onChange(of: lastSeen) { _ in posterURL = nil }
            .onChange(of: details) { _ in posterURL = nil }
            .onChange(of: contact) { _ in posterURL = nil
                includeContact = false
            }
            .onChange(of: includeContact) { _ in posterURL = nil }
            .onReceive(locationProvider.$location) { location in
                if receiveNearbyAlerts,
                   let location
                { subscriptionLocation = PawlyMapPoint.approximate(location.coordinate)
                    subscriptionSaved = false
                    Task {
                        await saveSubscription()
                    }
                }
            }
            .task { await loadSubscription() }
            .task(id: confirmedZone.map { "\($0.latitude),\($0.longitude)" }) {
                town = ""
                guard let zone = confirmedZone else { return }
                let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(
                    latitude: zone.latitude,
                    longitude: zone.longitude
                )).first
                if !Task.isCancelled { town = mark?.locality ?? mark?.subAdministrativeArea ?? "" }
            }
            .onDisappear { locationProvider.cancel() }
        }
    }

    @MainActor private func generatePoster() async {
        guard !generatingPoster, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        generatingPoster = true
        defer { generatingPoster = false }
        do {
            var image = await attachment.posterPhoto()
            if image == nil, let pet = pets.selectedPet, name == pet.name,
               let url = URL(string: pet.photoURL), url.scheme == "https",
               let (bytes, response) = try? await URLSession.shared.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200 { image = UIImage(data: bytes) }
            let poster = PawlyLostPetPoster(
                name: name,
                breed: breed,
                area: area,
                lastSeen: lastSeen,
                description: details,
                contact: includeContact ? contact : "",
                photo: image
            )
            let renderer = ImageRenderer(content: poster.environment(\.locale, posterLocale))
            renderer.scale = 3
            guard let rendered = renderer.uiImage, let data = rendered.jpegData(compressionQuality: 0.92) else {
                throw NSError(
                    domain: "PawlyPoster",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "No se pudo generar la imagen del cartel."]
                )
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                "PawlyShared",
                isDirectory: true
            )
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let safeName = name.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
            let url = directory
                .appendingPathComponent(
                    "pawly-se-busca-\(safeName.isEmpty ? "mascota" : safeName)-\(UUID().uuidString).jpg"
                )
            try data.write(to: url, options: .atomic)
            posterImage = rendered
            posterURL = url
            error = nil
            status = "Cartel creado en este dispositivo. Puedes compartir el JPG."
        } catch {
            self.error = PawlyServiceMessage.key(for: error)
        }
    }

    @MainActor private func loadSubscription() async {
        do {
            if let saved = try await community.loadLostPetSubscription() {
                confirmedZone = saved
                receiveNearbyAlerts = saved.enabled
                alertRadius = saved.radiusKm
                subscriptionLocation = CLLocationCoordinate2D(latitude: saved.latitude, longitude: saved.longitude)
                subscriptionSaved = true
            }
        } catch let loadError {
            subscriptionError = PawlyServiceMessage.key(for: loadError)
        }
    }

    @MainActor private func saveSubscription() async {
        guard !savingSubscription else { return }
        subscriptionError = nil
        savingSubscription = true
        defer { savingSubscription = false }
        do {
            if receiveNearbyAlerts {
                guard let coordinate = subscriptionLocation else {
                    error = "Permite el acceso a la ubicación para guardar las alertas."
                    return
                }
                try await community.saveLostPetSubscription(
                    enabled: true,
                    radiusKm: alertRadius,
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                )
                confirmedZone = try await community.loadLostPetSubscription()
            } else {
                try await community.disableLostPetSubscription()
                subscriptionLocation = nil
                confirmedZone = nil
                locationProvider.cancel()
            }
            subscriptionSaved = true
            error = nil
            status = "Preferencias de alertas guardadas."
        } catch let saveError {
            subscriptionError = PawlyServiceMessage.key(for: saveError)
        }
    }

    @MainActor private func publish() async {
        guard let uid = session.user?.uid else {
            error = "Inicia sesión para publicar el aviso."
            return
        }
        busy = true
        defer { busy = false }
        status = nil
        error = nil
        do {
            let media = try await attachment.upload(owner: uid, forPost: true)
            let message = "MASCOTA PERDIDA · \(name)\nZona: \(area)\nÚltima vez vista: \(lastSeen.isEmpty ? "No indicada" : lastSeen)\nContacto: \(!includeContact || contact.isEmpty ? "No indicado" : contact)\n\n\(details)"
            let postID = try await community.publish(
                text: message,
                petName: name,
                category: "LOST",
                imageURL: media.image,
                videoURL: media.video,
                lostArea: lostLocation
            )
            published = true
            guard let lostLocation else {
                status = "La publicación se ha creado, pero no se han enviado alertas por proximidad porque falta localizar la zona del aviso."
                return
            }
            do {
                let delivered = try await community.publishLostPetAlert(
                    postID: postID,
                    dogName: name,
                    coordinate: lostLocation
                )
                status = delivered > 0
                    ? "Aviso publicado. Se han entregado \(delivered) notificaciones push a dispositivos cercanos."
                    : "Aviso publicado y zona registrada. No había dispositivos cercanos habilitados para recibir alertas."
            } catch {
                status = "Aviso publicado. No se pudo confirmar el envío de alertas cercanas."
            }
        } catch let publishError {
            self.error = PawlyServiceMessage.key(for: publishError)
        }
    }
}
