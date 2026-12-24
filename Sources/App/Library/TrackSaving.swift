import AVFoundation
import Document
import Interop
import Render
import SwiftUI
import Transcription

/// One save of a take's separate tracks: how far it is, then where it went or what went wrong.
@MainActor
final class TrackSave: ObservableObject {
    nonisolated let id = UUID()
    /// The take's file name, and what is being saved, like `Camera`.
    let take: String, what: String
    @Published private(set) var progress = 0.0
    @Published private(set) var done: URL?
    @Published private(set) var problem: String?
    private var work: Task<Void, Never>?

    var running: Bool { done == nil && problem == nil }

    init(take: String, what: String, work: @escaping @Sendable (@escaping @Sendable (Double) -> Void) async throws -> URL, then: @escaping (TrackSave) -> Void) {
        (self.take, self.what) = (take, what)
        self.work = Task { [weak self] in
            let tell: @Sendable (Double) -> Void = { part in DispatchQueue.main.async { self?.progress = part } }
            let copying = Task.detached(priority: .userInitiated) { try await work(tell) }
            let result = await withTaskCancellationHandler { await copying.result } onCancel: { copying.cancel() }
            guard let self else { return }
            switch result {
            case let .success(url): done = url
            case let .failure(why) where why is CancellationError: problem = "Cancelled. Nothing was saved."
            case let .failure(why): problem = "Could not save \(what): \(why.localizedDescription)"
            }
            then(self)
        }
    }

    /// Something that can't be done at all.
    init(take: String, what: String, problem: String) { (self.take, self.what, self.problem) = (take, what, problem) }

    func cancel() { work?.cancel() }
}

extension AppModel {
    /// What a take is made of, with the words it has.
    nonisolated static func tracks(of movie: URL) async throws -> TakeTracks {
        let script = Take.load(for: movie)?.script?.lines
        return try await TakeTracks.of(movie, size: .saved(.standard)) { wav in Transcript.saved(for: wav).map { WordsToGetRight.apply($0, script: script) } }
    }

    func showTracks(_ take: TakeItem) {
        edit?.pause()
        if trackSave?.running != true { trackSave = nil }
        tracksOf = take
    }

    /// Why nothing can be saved now. nil: it can.
    var cantSaveTracks: String? {
        if state != .idle { return "Stop the take first. Then you can save." }
        return exporting && trackSave?.running != true && saving?.running != true ? "Wait for the export that's running." : nil
    }

    /// A take saved among the takes would be taken for one.
    nonisolated static func isAmongTakes(_ folder: URL, _ root: URL) -> Bool {
        let place = folder.resolvingSymlinksInPath().standardizedFileURL.path, root = root.resolvingSymlinksInPath().standardizedFileURL.path
        return place == root || place.hasPrefix(root + "/")
    }

    /// Saves one track, or all of them in a new folder. The finished video is made by the ordinary export.
    func save(_ picked: [TakeTracks.Track], all: Bool, of take: TakeItem, in given: URL? = nil) {
        guard cantSaveTracks == nil, !exporting, !picked.isEmpty else { return }
        guard let folder = given ?? pickFolder(Self.saveLocations.first, prompt: "Save Here") else { return }
        let what = all ? "the tracks" : picked[0].name
        guard !Self.isAmongTakes(folder, library.root) else {
            trackSave = TrackSave(take: take.name, what: what, problem: "Your takes are in that folder. Pick another one, so what you save isn't mistaken for a take.")
            return
        }
        let everyone = picked.contains { $0.kind == .everyone && $0.canSave }, separate = picked.filter { $0.kind != .everyone && $0.canSave }
        saving = nil
        trackSave = nil
        guard !separate.isEmpty else { return saveTo([take], folder: folder) }
        SaveLocations.use(folder, .standard)
        let saver = TrackSaver(name: ScriptFile.fileName(take.title))
        trackSave = TrackSave(take: take.name, what: what) { tell in
            all ? try await saver.saveAll(separate, in: folder, progress: tell) : try await saver.save(separate[0], in: folder, progress: tell)
        } then: { [weak self] save in
            guard let self else { return }
            objectWillChange.send()
            // Last, because it takes the longest: the copies are there already.
            if all, everyone, let done = save.done { saveTo([take], folder: done, listed: false) }
        }
    }

    /// One frame of the finished video.
    nonisolated static func finishedPicture(_ movie: URL) async -> CGImage? {
        guard let (media, t) = try? await EditorModel.laidOut(movie) else { return nil }
        let pieces = media.pieces(t)
        guard let built = try? media.build(t, pieces: pieces, picture: true, voice: false) else { return nil }
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 320, height: 320)
        return try? await maker.image(at: CMTime(seconds: min(1, pieces.reduce(0) { $0 + $1.length } / 2), preferredTimescale: 600)).image
    }
}
