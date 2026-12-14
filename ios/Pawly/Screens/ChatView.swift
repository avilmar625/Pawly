import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

struct ChatView: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: PawlyCommunityStore
    let chat: PawlyChat
    @State private var messages: [PawlyChatMessage] = []
    @State private var draft = ""
    @State private var error: String?
    private static let pageSize = 200
    @State private var messageLimit = ChatView.pageSize
    @State private var hasOlderMessages = false
    @State private var historyError: String?
    @State private var historyLoading = false
    @StateObject private var attachment = PawlyAttachmentDraft()
    @State private var sending = false
    @State private var choosingPoint = false
    @State private var mapLink: URL?
    @StateObject private var voice = PawlyVoiceDraft()
    @State private var nearBottom = true
    @State private var forceBottom = true
    @FocusState private var typing: Bool
    @State private var followKeyboard = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 9) {
                            if let historyError {
                                Text(LocalizedStringKey(historyError)).foregroundStyle(.secondary)
                                Button("Reintentar") { listen() }
                            } else if historyLoading {
                                ProgressView()
                            } else if messages.isEmpty {
                                Text("chat.empty").foregroundStyle(.secondary)
                            } else if hasOlderMessages {
                                Button("Cargar más") {
                                    messageLimit += Self.pageSize
                                    listen()
                                }
                            }
                            ForEach(messages) { message in
                                messageRow(message).id(message.id)
                                    .onAppear { if message.id == messages.last?.id { nearBottom = true } }
                                    .onDisappear { if message.id == messages.last?.id { nearBottom = false } }
                            }
                        }.padding(14)
                    }
                    .onChange(of: messages.last?.id) { newestID in
                        if let newestID, forceBottom || (nearBottom && !voiceOver) { proxy.scrollTo(
                            newestID,
                            anchor: .bottom
                        )
                        forceBottom = false
                        }
                    }
                    .onChange(of: typing) { focused in if focused { followKeyboard = nearBottom } }
                    .onReceive(NotificationCenter.default
                        .publisher(for: UIResponder.keyboardDidShowNotification).receive(on: DispatchQueue.main))
                    { _ in
                        if followKeyboard, !voiceOver,
                           let id = messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
                        followKeyboard = false
                    }
                }
                if let error { Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red) }
                composer
            }
            .background(PawlyColors.canvas)
            .navigationTitle(chat.otherUserName)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    NavigationLink { PawlyPublicProfile(userID: chat.otherUserID) } label: { HStack { PawlyChatAvatar(
                        userID: chat.otherUserID,
                        name: chat.otherUserName,
                        size: 30
                    )
                    Text(verbatim: chat.otherUserName).font(.headline)
                    } }
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
            .onAppear { listen() }
            .onDisappear { store.stopMessages()
                voice.cancel()
            }
            .sheet(isPresented: $choosingPoint) {
                PawlyMapPointPicker(query: "", point: nil, title: "Ubicación") { label, point in
                    mapLink = PawlyMapPoint.shareURL(point, name: label)
                }
            }
        }
    }

    private func listen() {
        historyLoading = true
        historyError = nil
        store.listenMessages(conversationID: chat.id, limit: messageLimit) { result in
            historyLoading = false
            switch result {
            case .success(let page):
                messages = page.0
                hasOlderMessages = page.1
                Task {
                    await store.markRead(conversationID: chat.id, messages: page.0)
                }
            case .failure(let error):
                messages = []
                hasOlderMessages = false
                historyError = PawlyServiceMessage.key(for: error)
            }
        }
    }

    @ViewBuilder private func messageRow(_ message: PawlyChatMessage) -> some View {
        HStack {
            if message.senderID == store.uid { Spacer(minLength: 28) }
            VStack(alignment: .leading, spacing: 5) {
                if let profile = message.sharedProfileUID {
                    NavigationLink { PawlyPublicProfile(userID: profile) } label: {
                        Label { Text(verbatim: message.text) } icon: { Image(systemName: "person.crop.rectangle") }
                            .foregroundStyle(message.senderID == store.uid ? .white : PawlyColors.ink)
                    }.buttonStyle(.borderless)
                } else if message.fileKind != "" {
                    PawlyPrivateMessageFile(store: store, chat: chat.id, message: message)
                    if !message.text.hasPrefix("🎙") && !message.text.hasPrefix("📎") { Text(verbatim: message.text) }
                } else if let url = PawlyMapPoint.sharedURL(in: message.text) {
                    Link(destination: url) { Label(
                        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                            .first(where: { $0.name == "q" })?.value ?? "Mapas",
                        systemImage: "map.fill"
                    ) }
                    if message.text
                        .contains("\n")
                    {
                        Text(verbatim: message.text.split(separator: "\n").dropLast().joined(separator: "\n"))
                    }
                } else if !message.text.isEmpty {
                    Text(message.text).foregroundStyle(message.senderID == store.uid ? .white : PawlyColors.ink)
                }
                if !message.imageURL.isEmpty, let url = URL(string: message.imageURL) {
                    PawlyThumbnail(url: url, width: 480)
                        .frame(width: 140, height: 100).clipShape(RoundedRectangle(cornerRadius: 10)).pawlyPhoto(url)
                }
                if !message.videoURL.isEmpty, let url = URL(string: message.videoURL) {
                    PawlyVideoPreview(url: url).frame(width: 140, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if message.senderID == store.uid && message.readBy.contains(chat.otherUserID) {
                    Text("Visto").font(.caption2).foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(12)
            .background(
                message.senderID == store.uid ? PawlyColors.accentFill : PawlyColors.surface,
                in: RoundedRectangle(cornerRadius: 15)
            )
            if message.senderID != store.uid { Spacer(minLength: 28) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading) {
            HStack {
                PawlyAttachmentPicker(draft: attachment).disabled(voice.hasAudio || voice.recording || mapLink != nil)
                Button { choosingPoint = true } label: {
                    Label("Ubicación", systemImage: "mappin").labelStyle(.iconOnly)
                }
                .disabled(voice.hasAudio || voice.recording || attachment.hasAttachment || attachment.loading)
                if voice.recording {
                    Button { voice.stop() } label: { Label("Detener", systemImage: "stop.fill") }
                } else if !voice.hasAudio {
                    Button { Task {
                        await voice.start()
                    } } label: {
                        Label("Grabar audio", systemImage: "mic.fill").labelStyle(.iconOnly)
                    }
                    .disabled(attachment.hasAttachment || attachment.loading || mapLink != nil || voice.requesting)
                }
                if voice.hasAudio || voice.recording {
                    Text(verbatim: "\(Int(voice.seconds)) s").monospacedDigit()
                    Button("Cancelar") { voice.cancel() }
                }
            }.buttonStyle(.borderless)
            if let issue = voice.error { Text(LocalizedStringKey(issue)).font(.caption) }
            if let mapLink { HStack { Label("Ubicación", systemImage: "map")
                Spacer()
                Link("Ver detalle", destination: mapLink)
                Button("Quitar") { self.mapLink = nil }
            } }
            HStack {
                TextField("Mensaje", text: $draft, axis: .vertical).accessibilityIdentifier("chat.draft")
                    .focused($typing).lineLimit(1 ... 4).textFieldStyle(.roundedBorder)
                if sending { ProgressView() }
                else {
                    Button(action: send) {
                        Label("Enviar", systemImage: "arrow.up.circle.fill").labelStyle(.iconOnly).font(.title)
                    }
                    .disabled(voice.recording || attachment
                        .loading ||
                        (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !attachment
                            .hasAttachment && !voice.hasAudio && mapLink == nil))
                }
            }
        }.padding(.horizontal).padding(.vertical, 5).disabled(sending)
    }

    private func send() {
        guard !sending else { return }
        sending = true
        let value = [draft, mapLink?.absoluteString ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        forceBottom = true
        Task {
            defer { sending = false }
            do {
                guard Auth.auth().currentUser != nil else { throw PawlyCommunityError.notSignedIn }
                guard Auth.auth().currentUser?.isEmailVerified == true else { throw PawlyCommunityError.verifyEmail }
                let file = try voice.file() ?? attachment.privateFile()
                let fallback = file?.kind == "m4a" ? "🎙 \(Int(voice.seconds)) s" : "📎"
                try await store.sendMessage(conversationID: chat.id, text: value.isEmpty ? fallback : value, file: file)
                voice.cancel()
                mapLink = nil
                draft = ""
                attachment.clear()
                error = nil
            } catch {
                self.error = PawlyServiceMessage.key(for: error)
            }
        }
    }
}

@MainActor private final class PawlyVoiceDraft: ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var requesting = false
    @Published private(set) var hasAudio = false
    @Published private(set) var seconds = 0.0
    @Published private(set) var error: String?
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var clock: Task<Void, Never>?
    private var generation = UUID()
    func start() async {
        guard !recording, !requesting else { return }
        cancel()
        let token = generation
        requesting = true
        defer { requesting = false }
        NotificationCenter.default.post(name: .pawlyVoiceWillPlay, object: nil)
        let session = AVAudioSession.sharedInstance()
        let allowed = await withCheckedContinuation { continuation in
            session.requestRecordPermission { @Sendable granted in continuation.resume(returning: granted) }
        }
        guard generation == token else { return }
        guard allowed else { error = "Permite el micrófono en Ajustes."
            return
        }
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("m4a")
            fileURL = url
            let device = try AVAudioRecorder(
                url: url,
                settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 24000,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 48000
                ]
            )
            guard device.record(forDuration: 60) else { throw PawlyCommunityError.invalidMessage }
            recorder = device
            recording = true
            clock = Task { [weak self] in
                while !Task.isCancelled, let self, self.recording {
                    if !device.isRecording { self.stop()
                        break
                    }
                    self.seconds = device.currentTime
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        } catch {
            cancel()
            self.error = "No se pudo grabar el audio."
        }
    }
    func stop() {
        guard let recorder else { return }
        seconds = max(seconds, recorder.currentTime)
        recorder.stop()
        self.recorder = nil
        recording = false
        hasAudio = seconds > 0
        clock?.cancel()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func cancel() {
        generation = UUID()
        stop()
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
        seconds = 0
        hasAudio = false
        error = nil
    }
    func file() throws -> (kind: String, data: Data)? {
        guard hasAudio, let fileURL else { return nil }
        return ("m4a", try Data(contentsOf: fileURL))
    }
}

private final class PawlyMessageTemporaryFile: ObservableObject {
    @Published var url: URL?
    deinit { if let url { try? FileManager.default.removeItem(at: url) } }
}

private struct PawlyPrivateMessageFile: View {
    let store: PawlyCommunityStore
    let chat: String
    let message: PawlyChatMessage
    @StateObject private var file = PawlyMessageTemporaryFile()
    private var local: URL? { file.url }
    @State private var busy = false
    @State private var issue: String?
    @State private var task: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading) {
            if let local {
                if message.fileKind == "jpg", let image = UIImage(contentsOfFile: local.path) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 140, height: 100).clipped()
                        .pawlyPhoto(local)
                } else if message.fileKind == "m4a" { PawlyAudioPlayback(url: local) }
                else { PawlyVideoPreview(url: local).frame(width: 140, height: 100) }
            } else {
                Button { task = Task {
                    await load()
                } } label: {
                    HStack { if busy { ProgressView() }
                        Label(
                            message.fileKind == "m4a" ? "Reproducir audio" : message
                                .fileKind == "jpg" ? "Abrir fotografía" : "Reproducir vídeo",
                            systemImage: message.fileKind == "m4a" ? "waveform" : message
                                .fileKind == "jpg" ? "photo" : "play.circle"
                        )
                    }
                }.disabled(busy).buttonStyle(.borderless)
            }
            if let issue { Text(LocalizedStringKey(issue)).font(.caption) }
        }
        .padding(message.fileKind == "m4a" ? 8 : 0)
        .background {
            if message.fileKind == "m4a" {
                RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground))
            }
        }
        .foregroundStyle(message.fileKind == "m4a" ? Color(uiColor: .label) : Color.primary)
        .tint(message.fileKind == "m4a" ? Color(uiColor: .label) : PawlyColors.primary)
        .task(id: message.id) { if local == nil { await load() } }
        .onDisappear { task?.cancel() }
    }
    @MainActor private func load() async {
        guard !busy, ["jpg", "mp4", "mov", "webm", "3gp", "m4a"].contains(message.fileKind) else { return }
        busy = true
        defer { busy = false }
        do {
            let bytes = try await store.privateFile(chat: chat, message: message)
            try Task.checkCancellation()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(message.fileKind)
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            file.url = url
            issue = nil
        } catch {
            if !Task.isCancelled { issue = PawlyServiceMessage.key(for: error) }
        }
    }
}
