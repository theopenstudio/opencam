import AVFoundation
import Document
import Foundation
import Jobs
import Render

/// One job as its page shows it. The log grows while it's open.
@MainActor
final class JobPage: ObservableObject, Identifiable {
    let id: String
    @Published private(set) var found: JobStore.Found
    @Published private(set) var steps: [JobStep] = []
    @Published private(set) var files: [JobStore.File] = []
    @Published private(set) var bytes: Int64 = 0
    /// What Claude wrote at the end, and what it couldn't do.
    @Published private(set) var summary = ""
    @Published private(set) var couldNot = ""
    /// The round that's shown.
    @Published private(set) var version: Int?
    @Published private(set) var video: URL?
    @Published private(set) var length: Double?
    /// Where the shown round is now, also after its take was moved.
    @Published private(set) var place: URL?
    /// How many of its layers are on the take now, when it made no video: that is what it made.
    @Published private(set) var laid = 0
    /// The same, with what each one is.
    @Published private(set) var onTake: JobLaid?
    /// The take with them is in the player.
    @Published private(set) var playsTake = false
    /// The finished frame of that take, width by height, so it's shown as large as it fits.
    @Published private(set) var shape: Double?
    /// The take can't be opened here.
    @Published private(set) var cantShow = false
    /// The steps that show what went in and what came out.
    @Published var opened: Set<String> = []
    let player = AVPlayer()

    private var next: UInt64 = 0
    /// Where Play starts, so the first overlay is seen coming in: the player waits on a frame where one shows.
    private var from: Double?
    /// The take as it is in the player.
    private var shown: Timeline?
    private(set) var showing: Task<Void, Never>?
    private var log: URL
    private var versions: [Int] = []

    init(_ found: JobStore.Found) {
        id = found.id
        self.found = found
        log = found.log
        player.actionAtItemEnd = .pause
    }

    var job: Job { found.job }

    func read(_ now: JobStore.Found) async {
        if found != now { found = now }
        if now.job.activity != nil {
            let lines = job.activitySteps
            if steps != lines { steps = lines }
            if summary != job.doing { summary = job.doing ?? "" }
            return
        }
        if log != now.log { (log, next, steps) = (now.log, 0, []) }
        let from = next, url = log, have = steps, project = now.project
        let read = await Task.detached(priority: .utility) { () -> (steps: [JobStep], next: UInt64, files: [JobStore.File], bytes: Int64, summary: String) in
            let (lines, next) = JobLog.read(url, from: from)
            let steps = JobLog.merged(lines, into: next < from ? [] : have)
            let files = JobStore.files(now.folder, steps: steps).filter { !JobStore.kept.contains($0.path) && !$0.path.hasPrefix("results/") }
            return (steps, next, files, JobStore.size(now.folder), (try? String(contentsOf: now.summary, encoding: .utf8)) ?? "")
        }.value
        // Another read came in between.
        guard next == from, url == log else { return }
        if steps != read.steps { steps = read.steps }
        next = read.next
        if files != read.files { files = read.files }
        if bytes != read.bytes { bytes = read.bytes }
        let parts = read.summary.components(separatedBy: "\n## Could not do\n")
        let (a, b) = (parts[0].trimmingCharacters(in: .whitespacesAndNewlines), parts.dropFirst().joined().trimmingCharacters(in: .whitespacesAndNewlines))
        if a != summary { summary = a }
        if b != couldNot { couldNot = b }
        let rounds = now.job.results.map(\.version)
        if rounds != versions {
            versions = rounds
            await show(rounds.last, root: project.deletingLastPathComponent())
        }
        if job.results.isEmpty { showTake() }
    }

    func show(_ v: Int?, root: URL? = nil) async {
        showing?.cancel()
        player.pause()
        version = v
        guard let result = job.results.first(where: { $0.version == v }) else {
            (video, length, place, shown, playsTake) = (nil, nil, nil, nil, false)
            return player.replaceCurrentItem(with: nil)
        }
        let found = found, root = root ?? found.project.deletingLastPathComponent()
        let (folder, movie, seconds) = await Task.detached(priority: .userInitiated) { () -> (URL, URL?, Double?) in
            let folder = JobStore(root: root).place(of: result, in: found)
            guard let movie = Self.video(in: folder) else { return (folder, nil, nil) }
            return (folder, movie, try? await AVURLAsset(url: movie).load(.duration).seconds)
        }.value
        guard version == v else { return }
        (place, video, length, playsTake) = (folder, movie, seconds, false)
        player.replaceCurrentItem(with: movie.map { AVPlayerItem(url: $0) })
    }

    /// A job that lays things on a take makes no file. What it made is the take itself, so that is shown, as it is now.
    /// Opening a take can take a while, so nothing waits for it, and a newer look takes the place of an older one.
    private func showTake() {
        showing?.cancel()
        showing = Task { [weak self] in await self?.openTake() }
    }

    private func openTake() async {
        let id = id, job = job, root = found.project.deletingLastPathComponent()
        let found = await Task.detached(priority: .utility) { () -> (own: JobLaid, all: Timeline)? in
            guard let own = JobStore(root: root).laid(job), let t = (try? Edit.load(for: own.movie))?.timeline else { return nil }
            return (own, t)
        }.value
        guard !Task.isCancelled, self.job.results.isEmpty else { return }
        let n = found?.own.layers.count ?? 0
        if laid != n { laid = n }
        if onTake != found?.own { onTake = found?.own }
        guard let found else {
            // They were deleted, or taken back.
            if playsTake { player.replaceCurrentItem(with: nil) }
            return (shown, playsTake, length) = (nil, false, nil)
        }
        // While it works the layers come and go, and opening a take is a lot of work.
        guard job.state.isOver, shown != found.all || !playsTake else { return }
        let opened = try? await Task.detached(priority: .userInitiated, operation: { try await EditorModel.laidOut(found.own.movie) }).value
        guard !Task.isCancelled, self.job.results.isEmpty else { return }
        guard let (media, t) = opened, let built = try? media.build(t, pieces: media.pieces(t), picture: media.hasPicture, voice: media.hasVoice) else { return cantShow = true }
        let item = AVPlayerItem(asset: built.asset)
        item.audioMix = built.mix
        item.videoComposition = built.video
        player.pause()
        player.replaceCurrentItem(with: item)
        let frame = media.frameSize(t)
        shape = frame.height > 0 ? frame.width / frame.height : nil
        (shown, length, playsTake, cantShow) = (found.all, built.asset.duration.seconds, true, false)
        // Where one shows best, so it's there before anyone clicks.
        let runs = t.layerRuns(media.pieces(t)).filter { $0.layer.by == id }, face = found.own.face?.id
        from = runs.map(\.start).min().map { max(0, $0 - 1) }
        if let run = runs.first(where: { $0.layer.id == face }) ?? runs.first { await player.seek(to: EditMedia.time((run.start + run.end) / 2), toleranceBefore: .zero, toleranceAfter: .zero) }
    }

    func play() async {
        if playsTake, let start = from {
            from = nil
            await player.seek(to: EditMedia.time(start), toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let item = player.currentItem, item.currentTime().seconds >= (length ?? .infinity) - 0.05 { await player.seek(to: .zero) }
        player.play()
    }

    /// The first one that plays, as the take's Exports menu picks it.
    nonisolated static func video(in folder: URL) -> URL? {
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return nil }
        return walk.compactMap { $0 as? URL }.filter { ["mp4", "mov", "m4v"].contains($0.pathExtension.lowercased()) }
            .min { ($0.pathComponents.count, $0.path) < ($1.pathComponents.count, $1.path) }
    }

    // MARK: Cost

    struct Cost: Equatable, Identifiable {
        let name: String, how: String, dollars: Double
        var id: String { name + how }
    }

    /// Claude's own, then each paid tool as the job reported it.
    var costs: [Cost] {
        var out = [Cost(name: "Claude", how: job.outside ? "in your own session, not counted" : "measured", dollars: job.money.claude)], place: [String: Int] = [:]
        for s in steps { if let d = s.dollars, d > 0, s.source == .reported {
            let name = s.tool ?? s.title
            if let n = place[name] { out[n] = .init(name: name, how: "reported", dollars: out[n].dollars + d) } else {
                place[name] = out.count
                out.append(.init(name: name, how: "reported", dollars: d))
            }
        } }
        return out
    }
}
