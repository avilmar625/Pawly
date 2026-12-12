import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyAvatarPlaceholder: View {
    var body: some View {
        Image(systemName: "person.fill").font(.system(size: 30)).foregroundStyle(PawlyColors.primary).frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        ).background(PawlyColors.mint, in: Circle())
    }
}
