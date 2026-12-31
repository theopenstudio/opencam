import Document
import Foundation
import Render

/// Owned by the take. Its basename follows the existing move, Trash and restore rules.
package struct Meeting: Codable, Equatable {
    package var notes = ""
    package var transcript = ""
    package var participants: [String] = []
    package var summary = ""
    package var provider = ""
    package var status = "Waiting for the recording"
    package var pending = true

    package init() {}

    package static func url(_ movie: URL) -> URL {
        movie.deletingPathExtension().appendingPathExtension("meeting.json")
    }

    package static func read(_ movie: URL) throws -> Meeting? {
        let decoder = JSONDecoder()
        guard let data = try SafeFile.read(url(movie), works: { (try? decoder.decode(Self.self, from: $0)) != nil }) else { return nil }
        return try decoder.decode(Self.self, from: data)
    }

    package static let excerptChanged = Notification.Name("OpenCam.meetingExcerptChanged")

    /// Re-read after each suspension so a late transcript or summary cannot undo typing.
    @MainActor @discardableResult
    package static func change(_ movie: URL, _ update: (inout Meeting) -> Void) throws -> Meeting {
        guard FileManager.default.fileExists(atPath: movie.path) else { throw RecorderError("The recording is unavailable.") }
        var meeting = try read(movie) ?? Meeting()
        let before = meeting
        update(&meeting)
        try SafeFile.write(JSONEncoder().encode(meeting), to: url(movie))
        if before.summary != meeting.summary || before.transcript != meeting.transcript {
            NotificationCenter.default.post(name: excerptChanged, object: movie)
        }
        return meeting
    }

    /// Resolve at read time. A moved project never points back to its previous folder.
    package static func assets(_ movie: URL) -> [URL] {
        let edit = try? Edit.load(for: movie)
        let names = (edit?.more ?? []).map(\.file) + (edit?.timeline?.files ?? []) + (edit?.timeline?.guestFiles ?? [])
        var seen = Set<URL>()
        let movies = [movie] + names.compactMap { EditMedia.find($0, near: movie) }
        return movies.flatMap { file -> [URL] in
            var urls = [file]
            if let wav = EditMedia.wav(of: file) { urls.append(wav) }
            urls += SceneFile.allScreenURLs(for: file)
            urls += Guest.voiceURLs(for: file)
            urls += ChatTrack.files(for: file)
            return urls
        }.filter { FileManager.default.fileExists(atPath: $0.path) && seen.insert($0).inserted }
    }
}
