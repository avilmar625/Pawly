import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct NewChatSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onStart: (PawlyIdentity) async throws -> Void
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                PawlyRecipientPicker(includeChats: true) { person in
                    guard !busy else { return }
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await onStart(person)
                            dismiss()
                        }
                        catch {
                            self.error = PawlyServiceMessage.key(for: error)
                        }
                    }
                }.disabled(busy)
                if busy { ProgressView() }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
            }.navigationTitle("Nuevo mensaje").toolbar { Button("Cancelar") { dismiss() }.disabled(busy) }
        }.interactiveDismissDisabled(busy)
    }
}
