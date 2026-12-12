import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlySongSearch: View {
    var select: (PawlySong) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var search = ""
    @State private var request = 0
    @State private var rows: [PawlySong] = []
    @State private var loading = false
    private enum SearchIssue { case empty, unavailable }
    @State private var issue: SearchIssue?
    var body: some View {
        NavigationStack {
            List {
                TextField("Canción o artista", text: $query).submitLabel(.search).onSubmit { search = query
                    request += 1
                }
                Button("Buscar") { search = query
                    request += 1
                }.disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if loading { ProgressView() }
                switch issue {
                case .empty: Text("music.search.empty")
                case .unavailable: Text("search.error.unavailable")
                case nil: EmptyView()
                }
                ForEach(rows) { song in
                    Button { select(song) } label: { Label(song.title, systemImage: "music.note") }
                }
            }.navigationTitle("Música").toolbar { Button("Cerrar") { dismiss() } }
                .task(id: request) {
                    guard !search.isEmpty else { return }
                    rows = []
                    issue = nil
                    loading = true
                    do {
                        let songs = try await PawlyMusicSearchService.shared.search(
                            search, country: Locale.current.region?.identifier ?? "ES"
                        )
                        try Task.checkCancellation()
                        rows = songs
                        if songs.isEmpty { issue = .empty }
                    } catch {
                        if Task.isCancelled { return }
                        issue = .unavailable
                    }
                    loading = false
                }
        }
    }
}
