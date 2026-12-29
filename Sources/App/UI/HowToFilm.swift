import AVFoundation
import SwiftUI

/// The film of a how-to: a picture with a play button that plays where it is, always without sound.
/// Nothing is loaded until it is on screen, and it stops when it leaves.
struct HowToFilm: View {
    let url: URL
    let name: String
    @StateObject private var film = HowToFilmModel()

    var body: some View {
        Button { film.toggle(url) } label: {
            ZStack {
                Color.black
                if let player = film.player {
                    PlayerView(player: player)
                } else if let picture = film.picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFit()
                }
                if !film.playing {
                    Image(systemName: "play.fill").font(.system(size: 20)).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(.black.opacity(0.6), in: Circle())
                        .overlay(Circle().strokeBorder(Kit.line))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Kit.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .frame(maxWidth: 480)
        .accessibilityLabel("\(film.playing ? "Pause" : "Play") the film of \(name)")
        .help(film.playing ? "Pauses the film." : "Plays a short film of this, without sound.")
        .background(GeometryReader { space in
            // On screen means some of it is inside the scroll view.
            let seen = space.bounds(of: .scrollView)?.intersects(CGRect(origin: .zero, size: space.size)) ?? true
            Color.clear.onChange(of: seen, initial: true) { _, seen in
                if seen { film.load(url) } else { film.stop() }
            }
        })
        .onDisappear { film.stop() }
    }
}

@MainActor
private final class HowToFilmModel: ObservableObject {
    @Published private(set) var picture: CGImage?
    /// Only from the first click until the film ends or leaves the screen.
    @Published private(set) var player: AVPlayer?
    @Published private(set) var playing = false
    private var asked = false
    private var end: NSObjectProtocol?

    func load(_ url: URL) {
        guard !asked else { return }
        asked = true
        Task { picture = await Self.firstPicture(url) }
    }

    func toggle(_ url: URL) {
        if playing {
            player?.pause()
        } else {
            if player == nil { start(url) }
            player?.play()
        }
        playing.toggle()
    }

    func stop() {
        player?.pause()
        player = nil
        playing = false
        if let end { NotificationCenter.default.removeObserver(end) }
        end = nil
    }

    private func start(_ url: URL) {
        let item = AVPlayerItem(url: url), made = AVPlayer(playerItem: item)
        made.isMuted = true
        made.volume = 0
        made.preventsDisplaySleepDuringVideoPlayback = false
        end = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            // Back to the picture and the play button.
            MainActor.assumeIsolated { self?.stop() }
        }
        player = made
    }

    /// The first frame that is not black: a film may fade in.
    private static func firstPicture(_ url: URL) async -> CGImage? {
        let frames = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        frames.appliesPreferredTrackTransform = true
        // The frame asked for, not the nearest key frame, which can be the black first one.
        frames.requestedTimeToleranceBefore = .zero
        frames.requestedTimeToleranceAfter = .zero
        frames.maximumSize = CGSize(width: 960, height: 960)
        var found: CGImage?
        for second in [0.0, 0.5, 1, 2] {
            guard let frame = try? await frames.image(at: CMTime(seconds: second, preferredTimescale: 600)).image else { continue }
            found = frame
            if !isDark(frame) { break }
        }
        return found
    }

    private static func isDark(_ image: CGImage) -> Bool {
        var pixels = [UInt8](repeating: 0, count: 64)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let small = CGContext(data: buffer.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            small.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return buffer.reduce(0) { $0 + Int($1) } / 64 < 16
        }
    }
}
