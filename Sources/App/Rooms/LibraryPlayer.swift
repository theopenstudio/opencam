import AVFoundation
import Combine
import Document
import Render
import SwiftUI

/// Plays the clip that is open.
@MainActor
final class LibraryPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var playing = false
    @Published private(set) var time = 0.0
    @Published private(set) var length = 0.0
    @Published private(set) var loading = false
    @Published private(set) var problem: String?
    /// What is on screen: nil when there is nothing that plays.
    @Published private(set) var file: URL?
    private var spare: URL?
    private var watch: Any?, state: AnyCancellable?, item: AnyCancellable?
    private var seeking = false, seeks = 0
    private var opening: Task<Void, Never>?

    init() {
        // Tests never make a sound.
        setSound()
        player.actionAtItemEnd = .pause
        state = player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] s in
            MainActor.assumeIsolated { self?.playing = s != .paused }
        }
    }

    /// A take is being recorded, or people are in the room: clips play without sound, or it would be in the recording.
    @Published var quiet = false { didSet { setSound() } }
    private func setSound() { player.isMuted = quiet || NSClassFromString("XCTestCase") != nil }

    /// A camera's small copy is an MP4 with a name macOS doesn't know.
    nonisolated static func asset(_ url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: url.pathExtension.lowercased() == "lrf" ? [AVURLAssetOverrideMIMETypeKey: "video/mp4"] : nil)
    }

    /// `spare` plays when the first one can't, as when its drive is pulled out.
    func load(_ url: URL?, spare: URL? = nil, length: Double, at start: Double? = nil, play: Bool) {
        close()
        guard let url else { return }
        show(AVPlayerItem(asset: Self.asset(url)), url: url, spare: spare, length: length, at: start, play: play)
    }

    /// The take's original recording, with every continuation in its recorded order.
    func load(_ take: TakeItem, at start: Double? = nil, play: Bool) {
        close()
        loading = true
        length = take.length
        opening = Task { [weak self] in
            do {
                let built = try await Self.recording(take)
                guard !Task.isCancelled, let self else { return }
                let item = AVPlayerItem(asset: built.asset)
                item.audioMix = built.mix
                item.videoComposition = built.video
                self.loading = false
                self.show(item, url: take.movie, spare: nil, length: built.asset.duration.seconds, at: start, play: play)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.loading = false
                self.problem = "Could not play the whole take. " + error.localizedDescription
            }
        }
    }

    nonisolated private static func recording(_ take: TakeItem) async throws -> EditMedia.Built {
        var media = try await EditMedia.open(movie: take.movie, wav: take.wav)
        media.more = try await EditorModel.openMore(take.more, near: take.movie, voice: VoiceChoice(clean: false, sound: nil))
        guard media.more.allSatisfy({ $0.media != nil }) else { throw CocoaError(.fileNoSuchFile) }
        let timeline = Timeline()
        return try media.build(timeline, pieces: media.pieces(timeline), picture: true, voice: true)
    }

    private func show(_ new: AVPlayerItem, url: URL, spare: URL?, length: Double, at start: Double?, play: Bool) {
        (file, self.spare, self.length) = (url, spare == url ? nil : spare, length)
        item = new.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] s in
            MainActor.assumeIsolated {
                guard let self, self.player.currentItem === new else { return }
                if s == .readyToPlay, new.duration.isNumeric { self.length = new.duration.seconds }
                if s == .failed {
                    if let spare = self.spare { self.load(spare, length: self.length, at: self.time, play: play) } else { self.close() }
                }
            }
        }
        player.replaceCurrentItem(with: new)
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 15), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, t.isNumeric, !self.seeking { self.time = t.seconds } }
        }
        if let start { seek(start) }
        if play { player.play() }
    }

    func close() {
        opening?.cancel()
        opening = nil
        loading = false
        problem = nil
        player.pause()
        if let watch { player.removeTimeObserver(watch) }
        (watch, item) = (nil, nil)
        player.replaceCurrentItem(with: nil)
        (file, spare, time, length, seeking, playing) = (nil, nil, 0, 0, false, false)
    }

    func toggle() {
        guard file != nil else { return }
        if playing { return player.pause() }
        if length > 0, time >= length - 0.1 { seek(0) }
        player.play()
    }

    func pause() { player.pause() }

    func seek(_ to: Double) {
        guard file != nil else { return }
        let to = max(0, length > 0 ? min(to, length) : to)
        time = to
        seeking = true
        seeks += 1
        let mine = seeks
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.seeks == mine { self.seeking = false } } }
        }
    }
}

/// Play, where it is, and how long it is.
struct LibraryTransport: View {
    @ObservedObject var player: LibraryPlayer

    var body: some View {
        HStack(spacing: 12) {
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill") }
                .buttonStyle(.round(32)).help("Play or pause. Or press Space.").accessibilityLabel(player.playing ? "Pause" : "Play")
            GeometryReader { geo in
                let w = geo.size.width, at = player.length > 0 ? min(1, player.time / player.length) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.fill).frame(height: 6)
                    Capsule().fill(.white).frame(width: w * at, height: 6)
                    Circle().fill(.white).frame(width: 12, height: 12).offset(x: w * at - 6)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { player.seek($0.location.x / max(w, 1) * player.length) })
            }
            .frame(height: 24)
            .accessibilityElement().accessibilityLabel("Position").accessibilityValue(clockText(player.time))
            .accessibilityAdjustableAction { player.seek(player.time + ($0 == .increment ? 5 : -5)) }
            Text("\(clockText(player.time)) / \(clockText(player.length))").font(.kit(.small)).monospacedDigit().fixedSize()
            if player.quiet {
                Image(systemName: "speaker.slash.fill").font(.kit(.small)).foregroundStyle(Kit.amber)
                    .help("Clips play without sound while you record, so they are never in your recording.").accessibilityLabel("No sound while you record")
            }
        }
        .disabled(player.file == nil)
    }
}
