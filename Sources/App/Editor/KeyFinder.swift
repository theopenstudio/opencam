import Combine
import Document
import Foundation
import Render

/// Runs the looks for keys and passwords in screen recordings, one at a time, and keeps what they find with the take.
@MainActor
final class KeyFinder: ObservableObject {
    typealias Look = @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> [FoundKey]

    /// The one place the app says what looks at a file.
    nonisolated static let look: Look = { try await KeyScan.look(at: $0, progress: $1) }

    static let shared: KeyFinder = {
        let finder = KeyFinder()
        // Pictures and videos made of it before may show too much now.
        finder.changed.append { movie in
            Thumbs.shared.forget()
            HomeStills.forget()
            AppModel.shared.library.pictureAgain(movie)
            SnippetModel.shared.keysChanged(movie)
        }
        return finder
    }()

    /// How far the look at a take is, by its movie's path. Also 0 while it waits its turn.
    @Published private(set) var progress: [String: Double] = [:]
    /// Screen files that could not be read. Remembered until the app quits, so they aren't tried again and again.
    @Published private(set) var failed: Set<String> = []

    private let reads: Look
    var isOn: @MainActor () -> Bool
    /// Nothing is looked at while something is recorded.
    var mayLook: @MainActor () -> Bool
    /// The editor that has the take open. What is found goes through it, so neither saves over the other.
    var editor: @MainActor (URL) -> EditorModel?
    /// Where a take is now, if it was moved while it was looked at.
    var place: @MainActor (URL) -> URL
    /// Something was found, or chosen: pictures made of the take before may show too much.
    var changed: [@MainActor (URL) -> Void] = []

    private final class Job {
        let movie: URL
        var again: Bool
        var cancelled = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        init(_ movie: URL, again: Bool) { (self.movie, self.again) = (movie, again) }
    }
    private var queue: [Job] = []
    private var worker: Task<Void, Never>?
    private var reading: Task<[FoundKey], Error>?

    /// Tests make their own, so the app's one looks at nothing in them.
    nonisolated static var testing: Bool { NSClassFromString("XCTestCase") != nil }

    init(look: @escaping Look = KeyFinder.look,
         isOn: @escaping @MainActor () -> Bool = { !KeyFinder.testing && UserDefaults.standard.object(forKey: "findKeys") as? Bool ?? true },
         mayLook: @escaping @MainActor () -> Bool = { !AppModel.shared.recording && !AppModel.shared.isTaking && !SnippetModel.shared.isRecording && !AppModel.shared.call.isOn },
         editor: @escaping @MainActor (URL) -> EditorModel? = { movie in AppModel.shared.edit.flatMap { $0.take.movie == movie && !$0.closed ? $0 : nil } },
         place: @escaping @MainActor (URL) -> URL = { AppModel.shared.library.now($0) }) {
        (reads, self.isOn, self.mayLook, self.editor, self.place) = (look, isOn, mayLook, editor, place)
    }

    /// What is kept with the take now.
    func saved(_ movie: URL) -> KeysFound? {
        let at = place(movie)
        if let open = editor(at) { return open.keys }
        return (try? Edit.load(for: at))?.keys
    }

    func files(_ movie: URL) -> [(name: String, url: URL)] {
        let at = place(movie)
        return EditMedia.keyFiles(for: at, edit: (try? Edit.load(for: at)) ?? Edit())
    }

    private func unlooked(_ movie: URL) -> [(name: String, url: URL)] {
        let found = saved(movie)?.files ?? [:]
        return files(movie).filter { (found[$0.name]?.version ?? 0) < KeysFound.version }
    }

    /// A screen of it was not looked at yet, and can be.
    func needsLook(_ movie: URL) -> Bool { isOn() && unlooked(movie).contains { !failed.contains($0.url.path) } }
    func failed(_ movie: URL) -> Bool { !failed.isEmpty && unlooked(movie).contains { failed.contains($0.url.path) } }
    func isLooking(_ movie: URL) -> Bool { progress[movie.path] != nil }

    /// Looks at every screen file of the take that was not looked at, saves what is found with the take, and returns it.
    /// `first`: something waits for it, so it is next. `again`: the person asked, so everything is looked at again.
    @discardableResult
    func check(_ movie: URL, first: Bool = false, again: Bool = false) async -> KeysFound? {
        if again { failed.subtract(files(movie).map(\.url.path)) }
        var job = queue.first { $0.movie == movie && !$0.cancelled }
        if job == nil {
            guard again ? !files(movie).isEmpty : needsLook(movie) else { return saved(movie) }
            job = Job(movie, again: again)
            queue.append(job!)
            progress[movie.path] = 0
        }
        guard let job else { return saved(movie) }
        job.again = job.again || again
        if first, let i = queue.firstIndex(where: { $0 === job }), i > 1 { queue.insert(queue.remove(at: i), at: 1) }
        await withCheckedContinuation { done in
            job.waiting.append(done)
            work()
        }
        return saved(movie)
    }

    /// Stops the look at a take. Who waits for it gets what there is.
    func cancel(_ movie: URL) {
        guard let i = queue.firstIndex(where: { $0.movie == movie }) else { return }
        queue[i].cancelled = true
        if i == 0 { reading?.cancel() } else { finish(queue[i]) }
    }

    private func work() {
        guard worker == nil else { return }
        worker = Task {
            while let job = queue.first {
                await run(job)
                finish(job)
            }
            worker = nil
        }
    }

    private func finish(_ job: Job) {
        queue.removeAll { $0 === job }
        if !queue.contains(where: { $0.movie == job.movie }) { progress[job.movie.path] = nil }
        let waiting = job.waiting
        job.waiting = []
        waiting.forEach { $0.resume() }
    }

    private func run(_ job: Job) async {
        var looked: Set<String> = []
        while !job.cancelled {
            guard mayLook() else {
                try? await Task.sleep(for: .milliseconds(200))
                continue
            }
            let all = files(job.movie), kept = saved(job.movie)?.files ?? [:]
            let left = all.filter { !looked.contains($0.name) && !failed.contains($0.url.path) && (job.again || (kept[$0.name]?.version ?? 0) < KeysFound.version) }
            guard let file = left.first else { return }
            let done = Double(all.count - left.count), count = Double(all.count), key = job.movie.path
            let tell: @Sendable (Double) -> Void = { part in
                Task { @MainActor [weak self] in
                    guard let self, self.progress[key] != nil else { return }
                    self.progress[key] = max(self.progress[key] ?? 0, (done + min(max(part, 0), 1)) / count)
                }
            }
            let reads = reads, url = file.url
            let task = Task.detached(priority: .utility) { try await reads(url, tell) }
            reading = task
            var interrupted = false
            let watch = Task {
                while !Task.isCancelled {
                    if !mayLook() { interrupted = true; task.cancel() }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            let result = await task.result
            watch.cancel()
            reading = nil
            if job.cancelled { return }
            switch result {
            case let .success(found):
                looked.insert(file.name)
                if !keep(found, file.name, of: job.movie) { failed.insert(file.url.path) }
            case let .failure(why):
                // Stopped for a recording: it is looked at again after.
                if interrupted || why is CancellationError { continue }
                failed.insert(file.url.path)
            }
        }
    }

    /// Into the take's edit, through the editor when it is open. false: it could not be saved.
    private func keep(_ found: [FoundKey], _ name: String, of movie: URL) -> Bool {
        let at = place(movie)
        let kept = change(at) { $0.put(found, for: name) }
        if kept { changed.forEach { $0(at) } }
        return kept
    }

    /// Changes what is kept, never over another change: both happen on the main actor, from what is there now.
    @discardableResult
    func change(_ movie: URL, _ body: (inout KeysFound) -> Void) -> Bool {
        let at = place(movie)
        if let open = editor(at) {
            var keys = open.keys ?? KeysFound()
            body(&keys)
            open.keep(keys: keys)
            return true
        }
        guard FileManager.default.fileExists(atPath: at.path), var edit = try? Edit.load(for: at) else { return false }
        var keys = edit.keys ?? KeysFound()
        body(&keys)
        edit.keys = keys
        do { try edit.save(for: at) } catch { return false }
        return true
    }

    /// What was chosen for some, or for all that are asked about.
    func choose(_ choice: FoundKey.Choice, _ ids: Set<UUID>, of movie: URL) {
        change(movie) { keys in
            for (name, file) in keys.files {
                for (i, key) in file.found.enumerated() where ids.contains(key.id) { keys.files[name]?.found[i].choice = choice }
            }
        }
        changed.forEach { $0(place(movie)) }
    }

    /// Those asked about, in the order they show.
    func asked(_ movie: URL) -> [FoundKey] {
        let keys = saved(movie)?.files ?? [:]
        return files(movie).flatMap { keys[$0.name]?.found.filter(\.asks) ?? [] }
    }
    func covered(_ movie: URL) -> [FoundKey] {
        let keys = saved(movie)?.files ?? [:]
        return files(movie).flatMap { keys[$0.name]?.found.filter(\.isCovered) ?? [] }
    }
}
