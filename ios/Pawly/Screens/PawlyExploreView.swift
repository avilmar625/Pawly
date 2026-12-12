import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyExploreView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let pages = ["Ideas", "Cerca", "Guardados", "Colecciones"]
    @State private var page = 0
    @State private var savedIdeas: Set<String> = []
    @StateObject private var collections = PawlyExploreCollectionsStore()
    @State private var nearMe = false
    @State private var query = ""
    @State private var area = ""
    @State private var ideaSearch: UUID?
    @State private var category = "Veterinarios"
    @Environment(\.locale) private var locale
    @State private var trailRequest: UUID?
    @State private var trails: [PawlyTrail] = []
    @State private var trailError: String?
    @State private var trailLoading = false
    @State private var results: [PawlyPlaceResult] = []
    @StateObject private var savedStore = PawlySavedPlacesStore()
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038),
        span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
    )
    @StateObject private var mapSearch = PawlyPlaceSearch()
    private var isSearching: Bool { mapSearch.searching }
    @State private var error: String?
    @StateObject private var locationProvider = PawlyLocationProvider()
    private let categories = [
        "Veterinarios",
        "Urgencias veterinarias",
        "Parques caninos",
        "Protectoras",
        "Playas para perros",
        "Restaurantes pet-friendly",
        "Alojamientos pet-friendly",
        "Rutas y senderos",
        "Tiendas de animales"
    ]
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    if typeSize.isAccessibilitySize {
                        ScrollView(.horizontal, showsIndicators: true) {
                            HStack(spacing: 8) {
                                ForEach(pages.indices, id: \.self) { index in
                                    Button { page = index } label: {
                                        Text(LocalizedStringKey(pages[index]))
                                            .font(.caption.weight(page == index ? .semibold : .regular))
                                            .fixedSize().padding(.horizontal, 10)
                                            .frame(minHeight: 44)
                                            .foregroundStyle(page == index ? PawlyColors.primary : PawlyColors.ink)
                                            .background(
                                                page == index ? PawlyColors.mint : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 12)
                                            )
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(page == index ? .isSelected : [])
                                    .accessibilityIdentifier("explore.section." + String(index))
                                }
                            }.padding(.vertical, 6)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("explore.sections.large")
                    } else {
                        ForEach(pages.indices, id: \.self) { index in
                            Button { page = index } label: {
                                Text(LocalizedStringKey(pages[index]))
                                    .font(.caption.weight(page == index ? .semibold : .regular))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(page == index ? PawlyColors.primary : PawlyColors.ink)
                                    .background(
                                        page == index ? PawlyColors.mint : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 12)
                                    )
                            }.buttonStyle(.plain).accessibilityAddTraits(page == index ? .isSelected : [])
                        }
                    }
                    NavigationLink { PawlyExploreMap(saved: savedStore.places, nearby: results, region: region)
                    } label: {
                        Label("Mapa de Pawly", systemImage: "map").labelStyle(.iconOnly).frame(
                            minWidth: 44,
                            minHeight: 44
                        )
                    }.accessibilityIdentifier("explore.map")
                }.padding(.horizontal, 4).background(PawlyColors.surface).zIndex(1)
                switch page {
                case 0:
                    PawlyExploreIdeasView(saved: $savedIdeas, collections: collections, onSearch: { category = $0
                        query = ""
                        page = 1
                        ideaSearch = UUID()
                    })
                case 2:
                    PawlyExploreSavedView(savedIdeas: $savedIdeas, savedPlaces: savedStore, onSearch: { category = $0
                        query = ""
                        page = 1
                        ideaSearch = UUID()
                    })
                case 3:
                    PawlyExploreCollectionsView(store: collections)
                default:
                    List {
                        VStack(alignment: .leading, spacing: 9) {
                            Picker("Categoría", selection: $category) {
                                ForEach(categories, id: \.self) { Text(LocalizedStringKey($0)) }
                            }.pickerStyle(.menu)
                            TextField("Ciudad o zona (ej. Málaga)", text: $area).accessibilityIdentifier("explore.area")
                                .textFieldStyle(.roundedBorder).onChange(of: area) { _ in nearMe = false }
                            Button { nearMe = true
                                locationProvider.request()
                            } label: { Label(
                                "Usar mi ubicación actual",
                                systemImage: "location.fill"
                            ).font(.caption.weight(.semibold)) }
                            TextField("Búsqueda concreta (opcional)", text: $query).textFieldStyle(.roundedBorder)
                            Button { Task {
                                await search()
                            }} label: { HStack { Spacer()
                                if isSearching { ProgressView().tint(.white) }
                                Label("Buscar lugares", systemImage: "magnifyingglass")
                                Spacer()
                            }}.buttonStyle(.borderedProminent).tint(PawlyColors.accentFill)
                                .disabled(isSearching)
                        }.padding()
                        if !results.isEmpty { Map(coordinateRegion: $region, annotationItems: results) { p in MapMarker(
                            coordinate: p.coordinate,
                            tint: .green
                        ) }.frame(height: 205) }
                        if let error {
                            Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red).padding(.horizontal)
                        }
                        if let message = savedStore
                            .message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
                        if let locationMessage = locationProvider
                            .message
                        {
                            Text(LocalizedStringKey(locationMessage)).font(.caption).foregroundStyle(.secondary)
                                .padding(.horizontal)
                        }
                        if category == "Rutas y senderos" {
                            Section("Waymarked Trails · OpenStreetMap") {
                                if trailLoading { ProgressView() }
                                if let trailError { Text(LocalizedStringKey(trailError)).font(.caption) }
                                ForEach(trails) { trail in
                                    if let url = URL(string: "https://www.openstreetmap.org/relation/\(trail.id)") {
                                        Link(destination: url) { Label(
                                            trail.name ?? trail.ref ?? "",
                                            systemImage: "figure.hiking"
                                        ) }
                                    }
                                }
                                Link(
                                    "© OpenStreetMap contributors · ODbL",
                                    destination: URL(string: "https://www.openstreetmap.org/copyright")!
                                )
                            }
                        }
                        Section("Resultados de Apple Maps") { ForEach(results) { p in VStack(
                            alignment: .leading,
                            spacing: 6
                        ) {
                            HStack { VStack(alignment: .leading, spacing: 3) { Text(p.name).font(.headline)
                                Text(p.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { savedStore.toggle(PawlySavedPlace(
                                id: p.id,
                                name: p.name,
                                subtitle: p.subtitle,
                                latitude: p.coordinate.latitude,
                                longitude: p.coordinate.longitude,
                                phone: p.phone
                            )) } label: {
                                Image(systemName: savedStore.places
                                    .contains(where: { $0.id == p.id }) ? "bookmark.fill" : "bookmark")
                                    .foregroundStyle(PawlyColors.primary)
                            }.buttonStyle(.plain)
                                .accessibilityLabel(savedStore.places
                                    .contains(where: { $0.id == p.id }) ? Text("Quitar de guardados") : Text("Guardar"))
                                .accessibilityValue(Text(verbatim: p.name)).disabled(savedStore.busy)
                            }
                            HStack { if let phone = p.phone,!phone.isEmpty,
                                        let tel = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })")
                                {
                                    Link(
                                        "Llamar",
                                        destination: tel
                                    )
                                }
                                Spacer()
                                Button("Cómo llegar") {
                                    p.mapItem
                                        .openInMaps(
                                            launchOptions: [
                                                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
                                            ]
                                        )
                                }
                            }.font(.caption.weight(.semibold))
                        }.padding(.vertical, 4) } }
                        if results.isEmpty && trails
                            .isEmpty && !trailLoading &&
                            !isSearching
                        {
                            VStack(spacing: 8) {
                                Image(systemName: "map").font(.largeTitle).foregroundStyle(PawlyColors.primary)
                                Text("Explora cerca de ti").font(.headline)
                                Text("Elige una categoría y una zona para encontrar servicios y lugares pet-friendly.")
                                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            }.padding(25)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }.background(PawlyColors.canvas).navigationTitle("Explorar").toolbar(.hidden, for: .navigationBar)
                .task {
                    savedIdeas = Set(UserDefaults.standard.stringArray(forKey: ideaKey) ?? [])
                    await savedStore.load()
                    await collections.load()
                }
                .onDisappear { mapSearch.cancel()
                    locationProvider.cancel()
                }
                .onChange(of: [category, query, area]) { _ in mapSearch.cancel()
                    results = []
                    trails = []
                    trailRequest = nil
                    trailLoading = false
                    trailError = nil
                    error = nil
                }
                .onChange(of: page) { _ in mapSearch.cancel() }
                .task(id: ideaSearch) { if ideaSearch != nil && page == 1 { await search() } }
                .onChange(of: savedIdeas) { value in UserDefaults.standard.set(Array(value), forKey: ideaKey) }
                .onReceive(locationProvider.$location) { value in
                    if nearMe, let value {
                        region = MKCoordinateRegion(
                            center: value.coordinate,
                            latitudinalMeters: 20000,
                            longitudinalMeters: 20000
                        )
                        Task {
                            await search()
                        }
                    }
                }
        }
    }
    private var ideaKey: String { "pawly.ideas.\(Auth.auth().currentUser?.uid ?? "guest")" }
    @MainActor private func search() async {
        error = nil
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines),
            place = area.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = [term.isEmpty ? category : term, nearMe ? "" : place].filter { !$0.isEmpty }
            .joined(separator: " ")
        if nearMe {
            guard let coordinate = locationProvider.location?.coordinate else { error = "Esperando ubicación. Comprueba el permiso de iOS."
                return
            }
            request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
        }
        let token = UUID()
        trailRequest = token
        let includeTrails = category == "Rutas y senderos" && term.isEmpty
        if includeTrails {
            request.naturalLanguageQuery = ["senderismo", nearMe ? "" : place].filter { !$0.isEmpty }
                .joined(separator: " ")
            trailLoading = true
            trailError = nil
        }
        async let external: Void = loadTrails(enabled: includeTrails, place: place, token: token)
        defer { if trailRequest == token { trailLoading = false } }
        do {
            let found = try await mapSearch.results(for: request)
            results = found.prefix(35)
                .map { item in
                    let address = [item.placemark.thoroughfare, item.placemark.locality].compactMap { $0 }
                        .joined(separator: ", ")
                    return PawlyPlaceResult(
                        id: "\(item.placemark.coordinate.latitude):\(item.placemark.coordinate.longitude)",
                        name: item.name ?? "Lugar",
                        subtitle: address,
                        coordinate: item.placemark.coordinate,
                        phone: item.phoneNumber,
                        mapItem: item
                    )
                }
            if let first = results.first { region = MKCoordinateRegion(
                center: first.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.07, longitudeDelta: 0.07)
            ) }
            if results
                .isEmpty &&
                !includeTrails { error = "No se han encontrado resultados. Prueba con otra zona o término." }
        } catch is CancellationError {
            return
        } catch {
            self.error = "search.error.unavailable"
        }
        await external
    }
    @MainActor private func loadTrails(enabled: Bool, place: String, token: UUID) async {
        guard enabled else { return }
        do {
            let point: CLLocationCoordinate2D
            if nearMe, let fix = locationProvider.location { point = fix.coordinate }
            else if !place.isEmpty {
                guard let location = try await CLGeocoder().geocodeAddressString(place).first?.location
                else { throw CLError(.geocodeFoundNoResult) }
                point = location.coordinate
            } else { return }
            guard trailRequest == token,!Task.isCancelled else { return }
            let rows = try await PawlyTrailDirectory.shared.routes(near: point, language: locale.identifier)
            guard trailRequest == token,!Task.isCancelled else { return }
            trails = rows
            if rows.isEmpty { trailError = "No hay rutas señalizadas en esta zona." }
        } catch {
            if trailRequest == token && !Task.isCancelled { trailError = "No se pudieron cargar las rutas." }
        }

    }
}

struct PawlyPlaceResult: Identifiable { let id: String
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let phone: String?
    let mapItem: MKMapItem
}
