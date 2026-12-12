import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlyEmptyState: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 38)).foregroundStyle(PawlyColors.primary).padding(20).background(
                PawlyColors.mint,
                in: Circle()
            )
            Text(LocalizedStringKey(title)).font(.title3.bold()).foregroundStyle(PawlyColors.ink)
            Text(LocalizedStringKey(detail)).font(.subheadline).multilineTextAlignment(.center)
                .foregroundStyle(PawlyColors.muted).padding(
                    .horizontal,
                    28
                )
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(PawlyColors.canvas)
    }
}
