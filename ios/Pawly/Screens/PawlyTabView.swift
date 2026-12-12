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
    @EnvironmentObject private var session: PawlySession
    private struct AgendaScope: Equatable {
        let pet: PawlyPet?
        let verified: Bool
    }

    @StateObject private var pets = PawlyPetStore()
    @StateObject private var pushRouter = PawlyPushRouter.shared
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedTab: Section = .pet
    @State private var columns: NavigationSplitViewVisibility = .all

    private enum Section: String, CaseIterable {
        case pet, community, explore, more

        var label: Label<Text, Image> {
            switch self {
            case .pet: return Label("Mi perro", systemImage: "pawprint.fill")
            case .community: return Label("Comunidad", systemImage: "person.3.fill")
            case .explore: return Label("Explorar", systemImage: "safari.fill")
            case .more: return Label("Más", systemImage: "ellipsis")
            }
        }

        @MainActor @ViewBuilder var screen: some View {
            switch self {
            case .pet: PawlyMyPetView()
            case .community: CommunityView()
            case .explore: PawlyExploreView()
            case .more: PawlyMoreHubView()
            }
        }
    }

    private var sidebarSelection: Binding<Section?> {
        Binding(get: { selectedTab }, set: { if let section = $0 { selectedTab = section } })
    }

    @ViewBuilder private func tabContent(_ section: Section) -> some View {
        if typeSize.isAccessibilitySize {
            // Keep navigation and scroll views inside the tab's safe area. A nonzero
            // gap prevents UIKit extending a scroll view under the translucent bar.
            section.screen.padding(.bottom, 8).clipped()
        } else {
            section.screen
        }
    }

    var body: some View {
        Group {
            if UIDevice.current.userInterfaceIdiom == .pad && widthClass == .regular {
                NavigationSplitView(columnVisibility: $columns) {
                    List(Section.allCases, id: \.self, selection: sidebarSelection) { section in
                        section.label.tag(section)
                            .accessibilityIdentifier("sidebar." + section.rawValue)
                    }
                    .listStyle(.sidebar)
                    .navigationTitle("Pawly")
                } detail: {
                    selectedTab.screen
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                TabView(selection: $selectedTab) {
                    ForEach(Section.allCases, id: \.self) { section in
                        tabContent(section).tabItem { section.label }.tag(section)
                    }
                }
                .toolbarBackground(PawlyColors.surface, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { PawlyOfflineNotice() }
        .environmentObject(pets)
        .environmentObject(pushRouter)
        .onReceive(pushRouter.$destination.compactMap { $0 }) { _ in
            selectedTab = .community
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { PawlyReminderStore.shared.rescheduleAll() }
        }
        .task { await pets.loadPets()
            pets.startListening()
        }
        .task(id: AgendaScope(pet: pets.selectedPet, verified: session.user?.isEmailVerified == true)) {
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
