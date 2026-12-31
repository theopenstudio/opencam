import AVFoundation
import SwiftUI

/// Only the pointer owner gets a decoder. Moving across a row never opens the files.
@MainActor
final class HoverPlayback: ObservableObject {
    private static weak var owner: HoverPlayback?
    @Published private(set) var player: AVPlayer?
    private var pending: Task<Void, Never>?
    private var origin = 0.0
    private var lastSeek = -1.0

    func move(_ url: URL, fraction: Double) {
        guard url.isFileURL else { return }
        if Self.owner !== self {
            Self.owner?.stop()
            Self.owner = self
            pending = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self, Self.owner === self else { return }
                let player = AVPlayer()
                player.isMuted = true
                player.volume = 0
                player.allowsExternalPlayback = false
                player.replaceCurrentItem(with: AVPlayerItem(url: url))
                self.player = player
                player.play()
            }
        }
        guard let player else { origin = fraction; return }
        guard lastSeek >= 0 || abs(fraction - origin) > 0.025,
              let duration = player.currentItem?.duration.seconds, duration.isFinite, duration > 0 else { return }
        let seconds = min(max(0, duration - 0.04), max(0, fraction * duration))
        guard abs(seconds - lastSeek) > 0.05 else { return }
        lastSeek = seconds
        player.pause()
        let tolerance = CMTime(seconds: 0.12, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    func stop() {
        if Self.owner === self { Self.owner = nil }
        pending?.cancel()
        pending = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        lastSeek = -1
    }
}

struct HoverPreview: View {
    let url: URL?
    @StateObject private var playback = HoverPlayback()

    var body: some View {
        GeometryReader { size in
            Color.clear.overlay {
                if let player = playback.player { PlayerView(player: player).allowsHitTesting(false) }
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                if case let .active(point) = phase, let url {
                    playback.move(url, fraction: point.x / max(1, size.size.width))
                } else { playback.stop() }
            }
        }
        .onDisappear { playback.stop() }
        .onChange(of: url) { playback.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in playback.stop() }
    }
}
