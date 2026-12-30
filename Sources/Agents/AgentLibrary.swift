import Document
import Editing
import Foundation
import Render
import Transcription

/// What another program may know about the takes. It only reads.
package struct AgentLibrary {
    package static let unsorted = "Unsorted"
    let root: URL

    package init(root: URL) { self.root = root }

    package struct Take {
        package let movie: URL, project: String, edit: Edit, recording: Document.Take?
        package var id: String { AgentLibrary.id(movie) }
        var title: String { edit.title ?? movie.deletingPathExtension().lastPathComponent }
        var timeline: Timeline { edit.timeline ?? Timeline(marks: recording?.marks ?? [], splits: recording?.splits ?? [], removed: recording?.removed ?? []) }
        var length: Double { (recording?.duration ?? 0) + (edit.more ?? []).reduce(0) { $0 + $1.length } }
    }

    /// The same for the app and for the program that asks. Folders of older takes are projects, or dates.
    package static func project(of movie: URL) -> String {
        let name = (Package.of(movie)?.deletingPathExtension() ?? movie.deletingLastPathComponent()).lastPathComponent
        return name == "Inbox" || name.range(of: #"^\d{4}-\d\d-\d\d$"#, options: .regularExpression) != nil ? unsorted : name
    }

    package static func id(_ movie: URL) -> String { project(of: movie) + "/" + movie.deletingPathExtension().lastPathComponent }

    /// Newest first, without what was recorded into another take.
    package func takes() -> [Take] {
        let fm = FileManager.default
        var all: [Take] = []
        for folder in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, folder.lastPathComponent != "Scripts" else { continue }
            let media = folder.pathExtension == Package.ext ? folder.appendingPathComponent("media") : folder
            for movie in (try? fm.contentsOfDirectory(at: media, includingPropertiesForKeys: nil)) ?? [] where movie.pathExtension == "mov" {
                let name = movie.lastPathComponent
                guard !name.contains("_edit_v"), !SceneFile.isScreenFile(name), let edit = try? Edit.load(for: movie) else { continue }
                all.append(.init(movie: movie, project: Self.project(of: movie), edit: edit, recording: Document.Take.load(for: movie)))
            }
        }
        let parts = Set(all.flatMap { t in ((t.edit.more ?? []).map(\.file) + t.timeline.files + t.timeline.guestFiles).filter { $0 != t.movie.lastPathComponent } })
        let names = Set(all.map { $0.movie.deletingPathExtension().lastPathComponent })
        return all.filter { t in !parts.contains(t.movie.lastPathComponent) && !(t.edit.partOf.map { $0 != t.movie.deletingPathExtension().lastPathComponent && names.contains($0) } ?? false) }.sorted { date($0) > date($1) }
    }

    func projects() -> [String] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        let names = folders.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true && $0.lastPathComponent != "Scripts" }.map {
            Self.project(of: $0.pathExtension == Package.ext ? $0.appendingPathComponent("media/x.mov") : $0.appendingPathComponent("x.mov"))
        }
        return Set(names).sorted()
    }

    func date(_ take: Take) -> Date {
        take.recording?.startedAt ?? (try? take.movie.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    /// What was said in the recording itself. nil: there's no transcript yet. Parts recorded in later have their own times, so they're left out.
    func words(_ take: Take) async throws -> [Word]? {
        try await Self.words(of: take.movie, more: take.edit.more ?? [], script: take.recording?.script?.lines)
    }

    /// The same for the app: the recording and what continues it, on one clock.
    package static func words(of take: URL, more: [Edit.More], script: [String]?) async throws -> [Word]? {
        var files: [(URL, Double)] = [(take, .infinity)]
        if !more.isEmpty {
            files[0].1 = try await EditMedia.open(movie: take, wav: EditMedia.wav(of: take)).length
            for m in more { files.append((EditMedia.find(m.file, near: take) ?? take.deletingLastPathComponent().appendingPathComponent(m.file), m.length)) }
        }
        var at = 0.0, out: [Word] = [], any = false
        for (movie, length) in files {
            if let wav = EditMedia.wav(of: movie), let heard = await said(wav, script: script) {
                any = true
                out += heard.filter { $0.start < length }.map { Word(text: $0.text, start: $0.start + at, end: min($0.end, length) + at) }
            }
            at += length
        }
        return any ? out : nil
    }

    /// What is saved for one voice file, in its own time, as the editor reads it. nil: it hasn't been listened to.
    package static func said(_ wav: URL, script: [String]?) async -> [Word]? {
        guard let saved = Transcript.saved(for: wav) else { return nil }
        // With the person's words to get right, as in the editor.
        let words = WordsToGetRight.apply(saved, script: script)
        // Onto the sound, as in the editor.
        let peaks = try? await BlockingRead.run { _ in try EditMedia.peaks(of: wav) }
        return WordTimes.settled(words, peaks: peaks ?? [], rate: EditMedia.peakRate)
    }
}
