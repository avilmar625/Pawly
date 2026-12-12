import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct PawlySongCard: View {
    let song: PawlySong
    @State private var preview = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Link(destination: song.url) {
                Label { Text(verbatim: song.title) } icon: { Image(systemName: "music.note") }
            }
            Button { preview.toggle() } label: { Label(
                "Apple Music",
                systemImage: preview ? "chevron.up" : "play.circle"
            ) }.buttonStyle(.borderless)
            if preview { PawlySongEmbed(url: song.url).frame(height: 175) }
        }.padding(8).background(PawlyColors.mint, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct PawlySongEmbed: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.scrollView.isScrollEnabled = false
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        parts.host = "embed.music.apple.com"
        if let page = parts.url, context.coordinator.loaded != page {
            context.coordinator.loaded = page
            view.load(URLRequest(url: page))
        }
    }
    final class Coordinator { var loaded: URL? }
    func makeCoordinator() -> Coordinator { Coordinator() }
}
