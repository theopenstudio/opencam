import AVFoundation

/// Plays one sound of the Studio's list on this Mac. Tests use a silent one.
@MainActor
protocol SoundPlaying: AnyObject {
    var volume: Double { get set }
    /// Seconds into the file.
    var position: Double { get }
    /// It came to its end by itself.
    var onEnd: () -> Void { get set }
    func start() -> Bool
    func stop()
}

@MainActor
final class SoundPlayer: NSObject, SoundPlaying, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    var onEnd: () -> Void = {}
    var volume: Double { get { Double(player.volume) } set { player.volume = Float(newValue) } }
    var position: Double { player.currentTime }

    init(_ url: URL) throws {
        player = try AVAudioPlayer(contentsOf: url)
        super.init()
        player.delegate = self
    }

    func start() -> Bool { player.play() }
    func stop() { player.stop() }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.onEnd() }
    }
}
