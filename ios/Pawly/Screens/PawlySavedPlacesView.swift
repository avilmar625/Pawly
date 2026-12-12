import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlySavedPlacesView: View {
    @StateObject private var store = PawlySavedPlacesStore()
    var body: some View {
        List {
            if store.busy { ProgressView() }
            else if let message = store.message {
                Text(LocalizedStringKey(message)).foregroundStyle(.secondary)
                Button("Reintentar") { Task {
                    await store.load()
                } }
            }
            else if store.places
                .isEmpty { Text("Guarda lugares desde Explorar para tenerlos a mano.").foregroundStyle(.secondary) }
            ForEach(store.places) { p in VStack(alignment: .leading, spacing: 6) {
                Text(p.name).font(.headline)
                Text(p.subtitle).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Cómo llegar") {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(
                            latitude: p.latitude,
                            longitude: p.longitude
                        )))
                        item.name = p.name
                        item
                            .openInMaps(
                                launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving]
                            )
                    }
                    Spacer()
                    if let phone = p.phone,!phone.isEmpty,
                       let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })")
                    { Link(
                        "Llamar",
                        destination: url
                    ) }
                }
            }.padding(.vertical, 4).swipeActions { Button(role: .destructive) { store.remove(p) } label: { Label(
                "Eliminar",
                systemImage: "trash"
            ) }}}
        }.navigationTitle("Lugares favoritos").task { await store.load() }
    }
}
