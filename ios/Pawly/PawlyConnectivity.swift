import Network
import SwiftUI

@MainActor
final class PawlyConnectivity: ObservableObject {
    static let shared = PawlyConnectivity()
    @Published private(set) var offline = false
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in
                self?.offline = offline
            }
        }
        monitor.start(queue: DispatchQueue(label: "Pawly.Connectivity"))
    }
}

struct PawlyOfflineNotice: View {
    @ObservedObject private var connection = PawlyConnectivity.shared

    var body: some View {
        if connection.offline {
            Label("network.offline", systemImage: "wifi.slash")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PawlyColors.ink)
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(PawlyColors.peach)
                .accessibilityIdentifier("network.offline")
        }
    }
}
