import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyAboutView: View {
    var body: some View { List {
        Section { HStack { Spacer()
            PawlyLogo()
            Spacer()
        }.padding(.vertical, 18) }
        Section("Pawly") { LabeledContent(
            "Versión",
            value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        ) }
        Section("Uso responsable") {
            Text(
                "Pawly organiza información y recordatorios, pero no sustituye el diagnóstico ni las pautas de un profesional veterinario."
            )
            Text("Los avisos comunitarios de animales perdidos o encontrados no garantizan respuesta inmediata.")
        }
    }.navigationTitle("Acerca de Pawly") }
}
