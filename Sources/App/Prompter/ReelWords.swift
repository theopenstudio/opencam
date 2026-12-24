import AVFoundation
import Assist
import Capture
import Document
import Foundation
import Transcription

/// The words of a short video, for copying how it is written. yt-dlp and the speech reader are outside programs, so this has no unit test.
enum ReelWords {
    /// Where yt-dlp is, looked for in the usual places.
    static var program: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/yt-dlp", "/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp", "/Library/Frameworks/Python.framework/Versions/Current/bin/yt-dlp"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// Said before anything is fetched. The speech model is an add-on, and only downloaded when it is added.
    private static func checkEar() throws {
        guard Transcriber.Ear.picked == .bark, !Bark.isHere else { return }
        throw Trouble("Reading the words of a reel needs Transcripts, an add-on of \(AddOn.transcripts.size). Add it in Settings, Add-ons, then try again.")
    }

    /// Downloads into a temp folder, pulls the sound, transcribes, deletes the folder. Returns the words as one text.
    static func words(ofLink link: String) async throws -> String {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else {
            throw Trouble("That doesn't look like a link.")
        }
        guard let program else { throw Trouble("Getting a reel from a link needs yt-dlp. Drop the video in instead, or install it with: brew install yt-dlp") }
        try checkEar()
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("ftc-reel-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        // The link is its own argument and never goes through a shell. "--" ends the options, so nothing after it is read as one.
        // m4a or mp4 first: YouTube's best audio is otherwise Opus in WebM, which AVFoundation can't open.
        let ran = try await ClaudeCode.output(of: program, ["-f", "bestaudio[ext=m4a]/best[ext=mp4]/best", "--no-playlist", "-o", dir.appendingPathComponent("reel.%(ext)s").path, "--", link], limit: 180)
        guard ran.status == 0 else { throw Trouble("That reel couldn't be fetched.") }
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        guard let file = files.first(where: { $0.lastPathComponent.hasPrefix("reel.") }) else { throw Trouble("That reel couldn't be fetched.") }
        return try await words(of: AVURLAsset(url: file), in: dir)
    }

    static func words(ofVideo file: URL) async throws -> String {
        try checkEar()
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("ftc-reel-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        return try await words(of: AVURLAsset(url: file), in: dir)
    }

    private static func words(of asset: AVAsset, in dir: URL) async throws -> String {
        let wav = dir.appendingPathComponent("words.wav")
        guard try await Importer.sound(of: asset, to: wav) else { throw Trouble("That video has no sound to read.") }
        let words = try await Transcriber.words(of: wav, process: "Reel transcript")
        return words.map(\.text).joined(separator: " ")
    }
}
