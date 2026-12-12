import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlyTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var pets = PawlyPetStore()
    @StateObject private var pushRouter = PawlyPushRouter.shared
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            PawlyMyPetView().tabItem { Label("Mi perro", systemImage: "pawprint.fill") }.tag(0)
            CommunityView().tabItem { Label("Comunidad", systemImage: "person.3.fill") }.tag(3)
            PawlyExploreView().tabItem { Label("Explorar", systemImage: "safari.fill") }.tag(1)
            PawlyMoreHubView().tabItem { Label("Más", systemImage: "ellipsis") }.tag(4)
        }
        .safeAreaInset(edge: .top, spacing: 0) { PawlyOfflineNotice() }
        .environmentObject(pets)
        .environmentObject(pushRouter)
        .toolbarBackground(PawlyColors.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .onReceive(pushRouter.$destination.compactMap { $0 }) { _ in
            selectedTab = 3
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { PawlyReminderStore.shared.rescheduleAll() }
        }
        .task { await pets.loadPets()
            pets.startListening()
        }
        .task(id: pets.selectedPet) {
            let reminders = PawlyReminderStore.shared
            reminders.loadForCurrentUser()
            reminders.stopListening()
            guard let pet = pets.selectedPet, let user = Auth.auth().currentUser, user.isEmailVerified else { return }
            do {
                try await pets.ensureSharedPet(pet)
                try Task.checkCancellation()
                reminders.listenAgenda(ownerUID: pet.ownerUID ?? user.uid, petID: pet.id, petName: pet.name)
            } catch {
                if !Task.isCancelled { reminders.statusMessage = PawlyServiceMessage.key(for: error) }
            }
        }
        .onDisappear { pets.stopListening()
            PawlyReminderStore.shared.stopListening()
        }
    }
}
