import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyProfessionalProfile: Identifiable {
    let id: String
    let displayName: String
    let category: String
    let location: String
    let description: String
    let contact: String
    var contactURL: URL? {
        let value = contact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.contains("@"), let url = URL(string: "mailto:\(value)") { return url }
        if value.range(of: "^[+0-9() .-]+$", options: .regularExpression) != nil {
            let digits = value.filter { $0.isNumber || $0 == "+" }
            return URL(string: "tel:\(digits)")
        }
        if let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? "") { return url }
        return nil
    }
}

struct PawlyProfessionalDirectoryView: View {
    @Environment(\.locale) private var locale
    @StateObject private var locationProvider = PawlyLocationProvider()
    @State private var nearMe = false
    @State private var category = "Veterinario"
    @State private var query = ""
    @State private var area = ""
    @State private var results: [MKMapItem] = []
    @State private var pawlyProfessionals: [PawlyProfessionalProfile] = []
    @StateObject private var mapSearch = PawlyPlaceSearch()
    private var busy: Bool { mapSearch.searching }
    @State private var directoryRequest = UUID()
    @State private var loadingPawly = false
    @State private var message: String?
    private let categories = [
        "Veterinario",
        "Urgencias veterinarias",
        "Adiestramiento",
        "Peluquería canina",
        "Guardería para mascotas",
        "Fisioterapia",
        "Nutrición animal",
        "Tiendas de mascotas"
    ]
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    PawlyDirectoryMap(pins: results.enumerated().map { index, item in
                        PawlyDirectoryPin(
                            id: String(index),
                            name: item.name ?? "Profesional",
                            coordinate: item.placemark.coordinate
                        )
                    }) { id in if let n = Int(id), results.indices.contains(n) { results[n].openInMaps() } }
                    Section("Encuentra profesionales cerca") {
                        Picker("Servicio", selection: $category) {
                            ForEach(categories, id: \.self) { Text(LocalizedStringKey($0)) }
                        }
                        TextField("Ciudad o zona", text: $area).onChange(of: area) { _ in nearMe = false }
                        TextField("Nombre o servicio concreto", text: $query)
                        Button { nearMe = true
                            locationProvider.request()
                        } label: { Label(
                            "Buscar cerca de mi ubicación",
                            systemImage: "location.circle"
                        ) }
                        .buttonStyle(.borderless).disabled(busy)
                        if let locationMessage = locationProvider
                            .message
                        {
                            Text(LocalizedStringKey(locationMessage)).font(.caption).foregroundStyle(.secondary)
                        }
                        Button { Task {
                            await search()
                        } } label: { HStack { Spacer()
                            if busy { ProgressView() }
                            Label("Buscar en Mapas", systemImage: "magnifyingglass")
                            Spacer()
                        }}.disabled(busy)
                    }
                    if let message {
                        Section { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
                    }
                    Section("Profesionales de Pawly") {
                        if loadingPawly { ProgressView("Buscando profesionales de Pawly…") }
                        else if pawlyProfessionals
                            .isEmpty && message ==
                            nil
                        {
                            Text("Todavía no hay perfiles profesionales públicos de esta categoría.").font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(pawlyProfessionals) { professional in
                            VStack(alignment: .leading, spacing: 5) {
                                NavigationLink { PawlyPublicProfile(userID: professional.id) } label: {
                                    Text(professional.displayName).font(.headline)
                                }
                                Text([
                                    PawlyLanguage.text(professional.category, language: locale.identifier),
                                    professional.location
                                ].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                if !professional.description
                                    .isEmpty { Text(professional.description).font(.subheadline) }
                                if !professional.contact.isEmpty {
                                    Link(destination: professional.contactURL ?? URL(string: "https://pawly.app")!) {
                                        Label(professional.contact, systemImage: "paperplane")
                                    }.font(.caption.weight(.semibold))
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                    Section("Resultados de Apple Maps") {
                        if results
                            .isEmpty && !busy && message ==
                            nil
                        {
                            Text("Busca un servicio para ver opciones de Apple Maps.").font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                            Button { item.openInMaps() } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name ?? "Profesional").font(.headline).foregroundStyle(.primary)
                                    Text(item.placemark.title ?? item.placemark.locality ?? "Dirección no disponible")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Label("Abrir en Mapas", systemImage: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(PawlyColors.primary)
                                }
                            }.padding(
                                .vertical,
                                4
                            )
                        }
                    }
                }
            }.navigationTitle("Profesionales").navigationBarTitleDisplayMode(.inline).task { nearMe = true
                locationProvider.request()
                await loadPawlyProfessionals()
            }
            .onDisappear { mapSearch.cancel()
                locationProvider.cancel()
            }
            .onChange(of: [category, query, area]) { _ in mapSearch.cancel()
                results = []
                message = nil
            }
            .onChange(of: category) { _ in Task {
                await loadPawlyProfessionals()
            }}
            .onReceive(locationProvider.$location) { value in
                if nearMe && value != nil { Task {
                    await search()
                } }
            }
        }
    }
    @MainActor private func loadPawlyProfessionals() async {
        guard Auth.auth().currentUser != nil else { return }
        let token = UUID()
        directoryRequest = token
        let wanted = category.lowercased()
        loadingPawly = true
        defer { if directoryRequest == token { loadingPawly = false } }
        do {
            let snapshot = try await Firestore.firestore().collection("users")
                .whereField("isPublic", isEqualTo: true).whereField("accountType", isEqualTo: "professional")
                .limit(to: 100).getDocuments()
            var profiles: [PawlyProfessionalProfile] = snapshot.documents.compactMap { document in
                let data = document.data()
                guard data["accountType"] as? String == "professional" else { return nil }
                let category = data["professionalCategory"] as? String ?? ""
                let location = data["professionalLocation"] as? String ?? ""
                let description = data["professionalDescription"] as? String ?? ""
                let displayName = data["displayName"] as? String ?? data["username"] as? String ?? "Profesional"
                let publicContact = data["professionalPublicContact"] as? String ?? ""
                return PawlyProfessionalProfile(
                    id: document.documentID, displayName: displayName, category: category,
                    location: location, description: description, contact: publicContact
                )
            }
            .filter {
                wanted.isEmpty || $0.category.localizedCaseInsensitiveContains(wanted) || wanted
                    .contains($0.category.lowercased())
            }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
            let professionalIDs = profiles.indices.filter { profiles[$0].contact.isEmpty }
            for index in professionalIDs {
                let profile = snapshot.documents.first(where: { $0.documentID == profiles[index].id })
                guard profile?.get("professionalContactPublic") as? Bool == true else { continue }
                let privateDoc = try await Firestore.firestore().collection("users").document(profiles[index].id)
                    .collection("privateData").document("professionalContact").getDocument()
                let contact = privateDoc.get("value") as? String ?? ""
                if !contact.isEmpty {
                    profiles[index] = PawlyProfessionalProfile(
                        id: profiles[index].id,
                        displayName: profiles[index].displayName,
                        category: profiles[index].category,
                        location: profiles[index].location,
                        description: profiles[index].description,
                        contact: contact
                    )
                }
            }
            guard directoryRequest == token, !Task.isCancelled else { return }
            pawlyProfessionals = profiles
        } catch {
            guard directoryRequest == token, !Task.isCancelled else { return }
            message = PawlyServiceMessage.key(for: error)
        }
    }

    @MainActor private func search() async {
        message = nil
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? category : query
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = nearMe ? term : [term, area].filter { !$0.isEmpty }.joined(separator: " ")
        if nearMe {
            guard let coordinate = locationProvider.location?.coordinate else { message = "Esperando la ubicación. Comprueba el permiso de iOS."
                return
            }
            request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
        }
        do {
            results = try await mapSearch.results(for: request)
            if results.isEmpty { message = "No se encontraron resultados. Prueba otra zona o servicio." }
        }
        catch is CancellationError {
            return
        }
        catch {
            message = "search.error.unavailable"
        }
    }
}
