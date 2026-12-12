import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyGuideDetailView: View {
    let title: String
    let subtitle: String
    let icon: String
    let content: String
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: icon).font(.system(size: 38)).foregroundStyle(PawlyColors.primary).frame(
                    width: 76,
                    height: 76
                ).background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 22))
                Text(LocalizedStringKey(subtitle)).font(.title3.bold())
                Text(LocalizedStringKey(content)).font(.body).lineSpacing(5)
                Text(
                    "Información general. Adapta las recomendaciones a tu animal y consulta a profesionales cuando sea necesario."
                )
                .font(.caption).foregroundStyle(.secondary).padding(14).background(
                    PawlyColors.canvas,
                    in: RoundedRectangle(cornerRadius: 14)
                )
            }.padding(22)
        }.navigationTitle(LocalizedStringKey(title)).navigationBarTitleDisplayMode(.inline)
    }
}
