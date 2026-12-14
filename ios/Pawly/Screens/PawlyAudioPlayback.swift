import SwiftUI
import FirebaseFirestore
import PhotosUI
import UIKit
import AVKit
import WebKit
import MapKit
import FirebaseAuth
import Combine

extension Notification.Name {
    static let pawlyVoiceWillPlay = Notification.Name("pawly.voice.willPlay")
}

struct PawlyAudioPlayback: View {
    @ScaledMetric(relativeTo: .body) private var symbolSize: CGFloat = 18
    @Environment(\.dynamicTypeSize) private var typeSize
    let url: URL
    @State private var player: AVAudioPlayer?
    @State private var position = 0.0
    @State private var playing = false
    @State private var failed = false

    private func time(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        let layout = typeSize
            .isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button {
                do {
                    if player == nil { player = try AVAudioPlayer(contentsOf: url) }
                    guard let player else { return }
                    if playing { player.pause()
                        playing = false
                        return
                    }
                    NotificationCenter.default.post(name: .pawlyVoiceWillPlay, object: url)
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .spokenAudio)
                    try session.setActive(true)
                    player.currentTime = position >= player.duration ? 0 : position
                    playing = player.play()
                    failed = !playing
                } catch {
                    failed = true
                }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: symbolSize, weight: .bold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .frame(width: max(44, symbolSize + 18), height: max(44, symbolSize + 18))
                    .background(Color(uiColor: .label), in: Circle())
            }.buttonStyle(.plain).accessibilityLabel(playing ? "Pausar" : "Reproducir audio")
            VStack(alignment: .leading, spacing: 0) {
                Slider(value: Binding(get: { position }, set: { value in
                    position = value
                    player?.currentTime = value
                }), in: 0 ... max(0.01, player?.duration ?? 0))
                    .tint(Color(uiColor: .label))
                    .disabled(player == nil).accessibilityLabel("Posición de reproducción")
                    .accessibilityHint("ax.seek")
                    .accessibilityValue(Text(verbatim: time(position) + " / " + time(player?.duration ?? 0)))
                Text(verbatim: time(position) + " / " + time(player?.duration ?? 0)).font(.caption.monospacedDigit())
            }.frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 170)
        }
        .onAppear { player = try? AVAudioPlayer(contentsOf: url)
            failed = player == nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .pawlyVoiceWillPlay)) { notification in
            if notification.object as? URL != url { pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)) { _ in pause() }
        .task(id: playing) {
            guard playing, let player else { return }
            while !Task.isCancelled && player.isPlaying {
                position = player.currentTime
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            if !Task.isCancelled && playing { position = player.duration
                playing = false
            }
        }
        .onDisappear { pause()
            player = nil
        }
        if failed { Text("No se pudo reproducir el audio.").font(.caption) }
    }
    private func pause() {
        guard playing, let player else { return }
        position = player.currentTime
        player.pause()
        playing = false
    }
}
