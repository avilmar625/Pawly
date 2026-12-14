import FirebaseAuth
import AVKit
import ImageIO
import SwiftUI

enum PawlyMediaItem: Hashable {
    case photo(URL), video(URL)
    var url: URL { switch self { case .photo(let url), .video(let url): return url } }
    static func photos(_ values: [String]) -> [Self] {
        values.compactMap { URL(string: $0) }.filter { $0.scheme == "https" }.map(Self.photo)
    }
}

extension View {
    func pawlyPhoto(_ url: URL?, gallery: [String] = []) -> some View {
        modifier(PawlyMediaLink(item: url.map(PawlyMediaItem.photo), items: PawlyMediaItem.photos(gallery)))
    }
}

private struct PawlyMediaLink: ViewModifier {
    let item: PawlyMediaItem?
    let items: [PawlyMediaItem]
    @State private var showing = false

    @ViewBuilder func body(content: Content) -> some View {
        if let item, item.url.scheme == "https" || item.url.isFileURL {
            Button { showing = true } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.borderless).accessibilityLabel(item.isVideo ? "Reproducir vídeo" : "Abrir fotografía")
                .accessibilityValue(items
                    .count > 1 ? Text("\((items.firstIndex(of: item) ?? 0) + 1)/\(items.count)") : Text(verbatim: ""))
                .fullScreenCover(isPresented: $showing) {
                    PawlyMediaViewer(items: items.contains(item) ? items : [item], initial: item)
                }
        } else { content }
    }
}

private extension PawlyMediaItem {
    var isVideo: Bool { if case .video = self { return true }
        return false
    }
}

struct PawlyVideoPreview: View {
    let url: URL
    var inline = false
    @State private var privatePoster: UIImage?
    @State private var playing = false
    @State private var full = false
    var body: some View {
        Group {
            if playing && inline {
                PawlyFullVideo(url: url).overlay(alignment: .topTrailing) {
                    Button { playing = false
                        full = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").padding(12).background(
                            .black.opacity(0.6),
                            in: Circle()
                        ).foregroundStyle(.white)
                    }.accessibilityLabel("Pantalla completa").buttonStyle(.borderless)
                }
            } else {
                Button { if inline { playing = true } else { full = true } } label: { poster }
                    .buttonStyle(.borderless).accessibilityLabel("Reproducir vídeo")
            }
        }.fullScreenCover(isPresented: $full) { PawlyMediaViewer(items: [.video(url)], initial: .video(url)) }
            .onDisappear { playing = false }
    }

    var poster: some View {
        ZStack {
            Color.black
            if url.isFileURL {
                GeometryReader { geometry in
                    if let privatePoster {
                        Image(uiImage: privatePoster).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    }
                }.task(id: url) {
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 320, height: 240)
                    if let frame = try? await generator.image(at: .zero), !Task.isCancelled {
                        privatePoster = UIImage(cgImage: frame.image)
                    }
                }
            } else if let poster = PawlyVideoPoster.url(for: url) {
                GeometryReader { geometry in
                    AsyncImage(url: poster) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        case .empty: ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                        default: Color.clear
                        }
                    }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }
            }
            Image(systemName: "play.circle.fill").font(.system(size: 48)).foregroundStyle(.white)
        }
    }
}

private struct PawlyMediaViewer: View {
    let items: [PawlyMediaItem]
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss
    init(items: [PawlyMediaItem], initial: PawlyMediaItem) {
        self.items = items
        _index = State(initialValue: items.firstIndex(of: initial) ?? 0)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(items.indices, id: \.self) { i in
                    ZStack {
                        Color.black
                        switch items[i] {
                        case .photo(let url):
                            if abs(index - i) <= 1 { PawlyFullPhoto(url: url) }
                        case .video(let url):
                            if i == index { PawlyFullVideo(url: url) }
                        }
                    }.tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white, .black.opacity(0.7))
                    .frame(width: 48, height: 48)
            }.accessibilityLabel("Cerrar").padding(6)
        }.environment(\.colorScheme, .dark)
    }
}

private struct PawlyFullVideo: View {
    let url: URL
    @State private var player: AVPlayer?
    @State private var failed = false
    var body: some View {
        Group {
            if failed { Button("Reintentar") { start() } }
            else if let player, let item = player.currentItem {
                VideoPlayer(player: player)
                    .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                        guard self.player === player, player.currentItem === item else { return }
                        failed = status == .failed
                        if status == .readyToPlay { player.play() }
                    }
            } else { ProgressView() }
        }
        .onAppear { start() }
        .onDisappear { player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        }
    }

    private func start() {
        player?.pause()
        failed = false
        player = AVPlayer(url: url)
    }
}

private struct PawlyFullPhoto: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        Group {
            if let image { ZoomPhoto(image: image) }
            else if failed { Button("Reintentar") { attempt += 1 } }
            else { ProgressView() }
        }
        .task(id: attempt) {
            failed = false
            do {
                let file: URL
                if url.isFileURL { file = url }
                else {
                    let (download, response) = try await URLSession.shared.download(from: url)
                    guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode)
                    else { throw URLError(.badServerResponse) }
                    file = download
                }
                defer { if !url.isFileURL { try? FileManager.default.removeItem(at: file) } }
                let decoded = await Self.decode(file)
                try Task.checkCancellation()
                image = decoded
                failed = decoded == nil
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    nonisolated private static func decode(_ file: URL) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 3000
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private struct ZoomPhoto: UIViewRepresentable {
    let image: UIImage
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1.01
        }
    }
    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.maximumZoomScale = 5
        view.contentInsetAdjustmentBehavior = .never
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.panGestureRecognizer.isEnabled = false
        view.delegate = context.coordinator
        let photo = context.coordinator.imageView
        photo.contentMode = .scaleAspectFit
        photo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(photo)
        NSLayoutConstraint.activate([
            photo.leadingAnchor.constraint(equalTo: view.contentLayoutGuide.leadingAnchor),
            photo.topAnchor.constraint(equalTo: view.contentLayoutGuide.topAnchor),
            photo.trailingAnchor.constraint(equalTo: view.contentLayoutGuide.trailingAnchor),
            photo.bottomAnchor.constraint(equalTo: view.contentLayoutGuide.bottomAnchor),
            photo.widthAnchor.constraint(equalTo: view.frameLayoutGuide.widthAnchor),
            photo.heightAnchor.constraint(equalTo: view.frameLayoutGuide.heightAnchor)
        ])
        return view
    }
    func updateUIView(_ view: UIScrollView, context: Context) {
        if context.coordinator.imageView.image !== image {
            view.setZoomScale(1, animated: false)
            context.coordinator.imageView.image = image
        }
    }
}

struct PawlyDiaryGallery: View {
    let photos: [String]
    let videos: [String]
    var order: [Int] = []
    var body: some View {
        let stored = PawlyMediaItem.photos(photos) + videos.compactMap(URL.init(string:))
            .filter { $0.scheme == "https" }.map(PawlyMediaItem.video)
        let validOrder = order.count == stored.count && Set(order) == Set(stored.indices)
        let items = validOrder ? order.map { stored[$0] } : stored
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Group {
                            switch item {
                            case .photo(let url):
                                PawlyThumbnail(url: url, width: 360)
                            case .video(let url): PawlyVideoPreview(url: url).poster
                            }
                        }.frame(width: 150, height: 115).clipShape(RoundedRectangle(cornerRadius: 12))
                            .modifier(PawlyMediaLink(item: item, items: items))
                    }
                }
            }
        }
    }
}

struct PawlyPetGallery: View {
    let pet: PawlyPet
    @EnvironmentObject private var pets: PawlyPetStore
    @State private var dates: [PawlyMediaItem: Date] = [:]
    @State private var filter = 0
    @State private var newest = true
    @State private var cursor: PawlyGalleryCursor?
    @State private var more = false
    @State private var adding = false
    @State private var busy = false
    @State private var error: String?
    @StateObject private var image = PawlyAttachmentDraft()
    @StateObject private var clip = PawlyAttachmentDraft(maximumDuration: 60)

    private var visible: [PawlyMediaItem] {
        dates.keys.filter { filter == 0 || ($0.isVideo ? filter == 2 : filter == 1) }.sorted {
            let a = dates[$0] ?? .distantPast, b = dates[$1] ?? .distantPast
            if a == b { return $0.url.absoluteString < $1.url.absoluteString }
            return newest ? a > b : a < b
        }
    }

    @State private var highlighted: PawlyMediaItem?

    var body: some View {
        let items = visible
        let selection = highlighted.flatMap { items.contains($0) ? $0 : nil } ?? items.first
        PawlyListDetail(identifier: "gallery") { wide in
            ScrollView {
                HStack {
                    Picker("Filtrar", selection: $filter) { Text("Todos").tag(0)
                        Text("Fotografía").tag(1)
                        Text("Vídeo").tag(2)
                    }.pickerStyle(.menu)
                    Spacer()
                    Button { newest.toggle()
                        Task {
                            await load()
                        }
                    } label: { Label(
                        newest ? "Más recientes" : "Más antiguos",
                        systemImage: "arrow.up.arrow.down"
                    ) }.disabled(busy)
                }
                if adding {
                    PawlyMediaActions { PawlyDraftButtons(draft: image, video: false)
                        PawlyDraftButtons(draft: clip, video: true)
                    }
                    PawlyDraftPreview(draft: image)
                    PawlyDraftPreview(draft: clip)
                    Button("Guardar") { Task {
                        await save()
                    } }
                    .disabled(busy || image.loading || clip
                        .loading || (!image.hasAttachment && !clip.hasAttachment))
                }
                if let error { Text(LocalizedStringKey(error)).foregroundStyle(.red)
                    Button("Reintentar") { Task {
                        await load()
                    } }.disabled(busy)
                }
                if busy { ProgressView() }
                if !busy && error == nil && items.isEmpty && !more {
                    Text("gallery.empty").foregroundStyle(.secondary).padding()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 3)], spacing: 3) {
                    ForEach(items, id: \.self) { item in
                        let thumbnail = Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                            if item.isVideo { PawlyVideoPreview(url: item.url).poster }
                            else { PawlyThumbnail(url: item.url, width: 360) }
                        }.clipped()
                        if wide {
                            Button { highlighted = item } label: { thumbnail.contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .overlay(Rectangle().strokeBorder(
                                    selection == item ? PawlyColors.primary : .clear,
                                    lineWidth: 3
                                ).allowsHitTesting(false))
                                .accessibilityLabel(item.isVideo ? "Vídeo" : "Fotografía")
                                .accessibilityIdentifier("gallery.select")
                                .accessibilityAddTraits(selection == item ? .isSelected : [])
                        } else { thumbnail.modifier(PawlyMediaLink(item: item, items: items)) }
                    }
                }
                if more { Button("Cargar más") { Task {
                    await load(next: true)
                } }.disabled(busy) }
            }.padding(.horizontal)
        } detail: {
            if let item = selection {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                    if item.isVideo { PawlyVideoPreview(url: item.url).poster }
                    else { PawlyThumbnail(url: item.url, width: 1200) }
                }.clipped().modifier(PawlyMediaLink(item: item, items: items))
                    .accessibilityIdentifier("gallery.open")
                if let date = dates[item], date != .distantPast {
                    Text(date, format: .dateTime.day().month(.wide).year()).font(.headline)
                        .accessibilityIdentifier("gallery.date")
                }
            } else if !busy {
                Label("Galería", systemImage: "photo.on.rectangle").font(.headline)
                Text("gallery.empty").foregroundStyle(.secondary)
            }
        }.navigationTitle("Galería").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { adding.toggle() } label: { Label("Añadir", systemImage: "plus") } }
            .task(id: pet) { await load() }
    }

    @MainActor private func load(next: Bool = false) async {
        busy = true
        defer { busy = false }
        do {
            try await pets.ensureSharedPet(pet)
            var found = next ? dates : [:]
            if !next {
                let diary = try await pets.loadDiary(pet)
                let care = try await pets.loadCareLogs(pet, limit: 100)
                for entry in diary {
                    for media in PawlyMediaItem.photos(entry.photos) + entry.videoURLs.compactMap(URL.init(string:))
                        .map(PawlyMediaItem.video)
                    {
                        found[media] = entry.date ?? entry.updatedAt ?? .distantPast
                    }
                }
                for entry in care {
                    for media in PawlyMediaItem
                        .photos(entry.photoURLs) { found[media] = entry.occurredAt ?? .distantPast }
                    if !entry.videoURL.isEmpty,
                       let url = URL(string: entry.videoURL) { found[.video(url)] = entry.occurredAt ?? .distantPast }
                }
                try Task.checkCancellation()
                dates = found
                cursor = nil
                more = false
            }
            let page = try await pets.galleryPage(pet, newest: newest, after: next ? cursor : nil)
            try Task.checkCancellation()
            for (media, date) in page.entries { found[media] = date }
            dates = found
            cursor = page.next
            more = page.next != nil
            error = nil
        } catch {
            if !Task.isCancelled { self.error = PawlyServiceMessage.key(for: error) }
        }
    }

    @MainActor private func save() async {
        guard !busy, let uid = Auth.auth().currentUser?.uid else { return }
        busy = true
        defer { busy = false }
        do {
            let picture = try await image.upload(owner: uid, prefix: "pet").image
            let video = try await clip.upload(owner: uid, prefix: "pet").video
            try await pets.addGalleryMedia(pet, image: picture, video: video)
            image.clear()
            clip.clear()
            adding = false
            await load()
        } catch {
            self.error = PawlyServiceMessage.key(for: error)
        }
    }
}

/// Keep the viewer URL intact and fall back when a delivery account restricts transformations.
struct PawlyThumbnail: View {
    let url: URL
    let width: Int

    var body: some View {
        let preview = PawlyImagePreview.url(url, width: width)
        AsyncImage(url: preview) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else if phase.error != nil && preview != url {
                AsyncImage(url: url) { fallback in
                    if let image = fallback.image { image.resizable().scaledToFill() }
                    else if fallback.error != nil { Image(systemName: "photo").accessibilityLabel("Fotografía") }
                    else { ProgressView() }
                }
            } else if phase.error != nil {
                Image(systemName: "photo").accessibilityLabel("Fotografía")
            } else {
                ProgressView()
            }
        }
    }
}
