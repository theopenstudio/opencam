import AppKit
import AVFoundation
import Capture
import Document
import Editing
import Interop
import Render
import SwiftUI

/// Videos that were filmed somewhere else.
extension AppModel {
    struct Importing {
        let id = UUID()
        var left: [(url: URL, project: String?)]
        var now: String?
        var count: Int
        var made: [URL] = []
        var problems: [String] = []
        /// An AI program asked for it, so the editor stays as it is.
        var quiet = false
        var running: Bool { now != nil || !left.isEmpty }
    }

    /// Camera cards that are plugged in.
    nonisolated static func cards(in volumes: URL = URL(fileURLWithPath: "/Volumes")) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: volumes, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appendingPathComponent("DCIM") }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func pickVideos(several: Bool, message: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = several
        panel.canChooseDirectories = several
        panel.message = message
        if let card = Self.cards().first { panel.directoryURL = card }
        return panel.runModal() == .OK ? panel.urls : []
    }

    func askImport() {
        guard state == .idle else { return say("Stop the take first") }
        importVideos(pickVideos(several: true, message: "Pick videos to copy into \(library.shownName). The originals stay where they are."))
    }

    /// Copied into the project on screen.
    func importVideos(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard state == .idle else { return say("Stop the take first") }
        let videos = Importer.videos(in: urls)
        guard !videos.isEmpty else { return say("No videos there. OpenCam opens MOV, MP4 and M4V.") }
        showTakes = true
        let new = videos.map { (url: $0, project: library.current) }
        if importing?.running == true {
            importing?.left += new
            importing?.count += new.count
            return
        }
        importing = Importing(left: new, count: new.count)
        importTask = Task { await importAll() }
    }

    private func importAll() async {
        while importing?.left.isEmpty == false, !Task.isCancelled {
            guard let next = importing?.left.removeFirst() else { break }
            importing?.now = next.url.lastPathComponent
            let folder = Package.url(next.project ?? TakeLibrary.inbox, in: library.root).appendingPathComponent("media")
            do {
                let made = try await Task.detached { [task = next.url] in try await Importer.bring(task, into: folder) }.cancellableValue
                importing?.made.append(made)
                SoundDefaults.apply(to: made, marks: [])
                library.reload()
            } catch {
                if !Task.isCancelled { importing?.problems.append("\(next.url.lastPathComponent): \(error.localizedDescription)") }
            }
        }
        importTask = nil
        guard var done = importing else { return }
        done.now = nil
        importing = done.made.isEmpty && done.problems.isEmpty ? nil : done
        if done.count == 1, !done.quiet, let movie = done.made.first, state == .idle, over == nil { openEditor(await TakeLibrary.item(movie)) }
        let id = done.made
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            MainActor.assumeIsolated { if let now = self?.importing, !now.running, now.problems.isEmpty, now.made == id { self?.importing = nil } }
        }
    }

    /// One video, for an AI program. The new take's movie.
    func importQuietly(_ url: URL, into project: String?) async throws -> URL {
        guard importing?.running != true else { throw TakeLibrary.Problem("OpenCam is importing something else. Try again when it's done.") }
        importing = Importing(left: [(url, project)], count: 1, quiet: true)
        let task = Task { await importAll() }
        importTask = task
        await task.value
        if let why = importing?.problems.first(where: { $0.hasPrefix(url.lastPathComponent + ":") }) { throw TakeLibrary.Problem(why) }
        guard let made = importing?.made.first else { throw TakeLibrary.Problem("The person stopped it.") }
        return made
    }

    /// The person, or an AI program they let, says it's right.
    func use(_ line: LineUpModel, then done: @escaping () -> Void = {}) {
        line.confirm {
            self.lineUp = nil
            self.library.reload()
            self.say(line.guest ? "Guest added. Their voice is a track of its own." : line.second ? "Second camera added. Press 1 or 2 to switch." : line.edit.timeline.hidden.isEmpty ? "Picture replaced" : "Picture replaced. Check that your blurs still cover things.")
            done()
        }
    }

    func cancelImport() {
        importing?.left = []
        importTask?.cancel()
    }

    // MARK: Footage

    /// Says so when Footage has brought in clips since last time.
    func checkFootage() {
        guard hasFootage else { return }
        let key = "footageSeen"
        guard let seen = UserDefaults.standard.object(forKey: key) as? Date else { return UserDefaults.standard.set(Date(), forKey: key) }
        Task {
            let new = await Task.detached { Self.fresh(FootageLibrary.clips(), since: seen) }.value
            if newClips != new { newClips = new }
        }
    }

    /// Not what OpenCam sent there itself.
    nonisolated static func fresh(_ clips: [FootageClip], since seen: Date) -> [FootageClip] {
        clips.filter { $0.file != nil && $0.take == nil && ($0.imported ?? .distantPast) > seen && !$0.name.hasPrefix("REC_") }
    }

    func sawFootage() {
        newClips = []
        UserDefaults.standard.set(Date(), forKey: "footageSeen")
    }

    // MARK: Lining up

    func startLineUp(_ take: TakeItem, second: Bool = false, guest: Bool = false) {
        guard state == .idle else { return say("Stop the take first") }
        guard Package.of(take.movie) != nil else { problem = "This take isn't in a project yet. Right-click it, choose Move to Project, and try again."; return }
        openEditor(take)
        guard let edit, edit.take.id == take.id else { return }
        edit.pause()
        lineUp = LineUpModel(edit, imported: Self.importedClips(library.takes), second: second, guest: guest)
    }

    func pickCameraFile() -> URL? { pickVideos(several: false, message: "Pick the video your camera recorded.").first }

    // MARK: Waiting for a camera file

    struct CameraOffer: Equatable {
        let take: TakeItem, clip: FootageClip
        var key: String { AppModel.key(take, clip) }
        var text: String {
            let time = clip.filmed.map { " from " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            return "Attach the camera clip\(time) to \(take.title)?"
        }
    }

    /// The real picture is on the camera's card.
    func wait(for movie: URL, _ length: Double) {
        do {
            var edit = try Edit.load(for: movie)
            edit.waiting = [.init(file: movie.lastPathComponent, length: length)]
            try edit.save(for: movie)
        } catch { problem = "Could not mark the take as waiting for a camera file: \(error.localizedDescription)" }
    }

    func stopWaiting(_ take: TakeItem) {
        do {
            var edit = try Edit.load(for: take.movie)
            edit.waiting = nil
            try edit.save(for: take.movie)
            library.reload()
        } catch { problem = error.localizedDescription }
    }

    /// Looks for the file a take is waiting for.
    func checkCameraFiles() {
        offerChecks += 1
        let mine = offerChecks, takes = library.takes, skipped = skippedOffers
        guard takes.contains(where: { !$0.waiting.isEmpty }) else { return cameraOffer = nil }
        Task {
            let found = await Task.detached { () -> CameraOffer? in
                let waiting = takes.filter { !$0.waiting.isEmpty }
                return Self.offer(takes, Self.importedClips(takes) + (await LineUpModel.clips(near: waiting.map(\.date))), skipped)
            }.value
            if mine == offerChecks, cameraOffer != found { cameraOffer = found }
        }
    }

    nonisolated static func importedClips(_ takes: [TakeItem]) -> [FootageClip] {
        takes.filter { $0.imported && $0.partOf == nil }.map {
            .init(id: $0.movie.path, name: $0.title, filmed: $0.date, imported: nil, length: $0.length, camera: "Imported", file: $0.movie, drive: nil, picture: nil)
        }
    }

    nonisolated static func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }

    /// The same clip can be on a card, in Footage and imported.
    nonisolated static func key(_ take: TakeItem, _ clip: FootageClip) -> String { take.id + "\n" + stem(clip.name) }

    /// The waiting take that an imported video was filmed with.
    func waiting(for take: TakeItem) -> TakeItem? {
        guard take.imported, take.partOf == nil else { return nil }
        let all = library.takes.filter { !$0.waiting.isEmpty && $0.partOf == nil && $0.id != take.id }
        let clips = Self.importedClips([take])
        return all.first { !LineUpModel.overlap(clips, $0.date, $0.length).isEmpty }
    }

    /// An imported video, or any other, as the picture of a take.
    func attach(_ movie: URL, to take: TakeItem) {
        let name = library.takes.first { $0.movie == movie && $0.imported }?.title
        startLineUp(take)
        lineUp?.use(movie, called: name)
    }

    /// With the file it already has.
    func lineUpAgain(_ take: TakeItem) {
        guard let p = take.misfit else { return }
        startLineUp(take)
        lineUp?.use(take.folder.appendingPathComponent(p.file), called: p.from)
    }

    /// The clip that shares the most time with a waiting take. One that's already here comes first, so it isn't copied again.
    nonisolated static func offer(_ takes: [TakeItem], _ clips: [FootageClip], _ skipped: Set<String>) -> CameraOffer? {
        for take in takes where !take.waiting.isEmpty && take.partOf == nil && take.misfit == nil {
            let had = Set(take.cameraFiles.map(stem))
            for w in take.waiting {
                // A part recorded later has its own time.
                let start = takes.first { $0.movie == take.folder.appendingPathComponent(w.file) }?.date ?? take.date
                func shared(_ c: FootageClip) -> Double {
                    let from = c.filmed?.timeIntervalSince(start) ?? 0
                    return min(from + c.length, w.length) - max(from, 0)
                }
                let fits = LineUpModel.overlap(clips, start, w.length).filter {
                    $0.file != nil && !had.contains(stem($0.name)) && !had.contains(stem($0.file!.lastPathComponent)) && !skipped.contains(key(take, $0))
                }
                func here(_ c: FootageClip) -> Bool { c.file?.deletingLastPathComponent() == take.folder }
                if let most = fits.max(by: { shared($0) < shared($1) }) {
                    let best = fits.first { here($0) && stem($0.name) == stem(most.name) } ?? most
                    return .init(take: take, clip: best)
                }
            }
        }
        return nil
    }

    func attach(_ offer: CameraOffer) {
        guard let file = offer.clip.file else { return }
        startLineUp(offer.take)
        // The name it's known by, so the same clip isn't offered again from somewhere else.
        lineUp?.use(file, called: offer.clip.name)
    }

    func notNow(_ offer: CameraOffer) {
        skippedOffers.insert(offer.key)
        checkCameraFiles()
    }

    func useOriginalPicture() {
        edit?.originalPicture()
        say("Your own recording again")
    }
}

extension Task where Failure == Error {
    /// Waits for it, and stops it if whoever waits is stopped.
    var cancellableValue: Success {
        get async throws { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } }
    }
}

/// Puts a camera's own file in place of the picture OpenCam recorded.
@MainActor
final class LineUpModel: ObservableObject, Identifiable {
    enum Step: Equatable { case pick, listening, found, copying, failed(String) }

    let edit: EditorModel
    @Published private(set) var step = Step.pick
    @Published private(set) var likely: [FootageClip] = []
    @Published private(set) var file: URL?
    /// A stretch of a recording with no pause in it. The camera may have kept running between them.
    struct Part: Identifiable, Equatable {
        let id: Int, host: URL
        /// In the recording's time. nil: from its start, or to its end.
        let start: Double?, end: Double?
        /// Where the two overlap, in the recording's time.
        let range: ClosedRange<Double>
        /// Seconds to add to get the same moment in the camera's file. nil: no match.
        let offset: Double?
        let sure: Bool
        /// Later in the camera's file, in frames.
        var nudge = 0
    }
    @Published private(set) var parts: [Part] = []
    @Published private(set) var picked = 0
    /// Nudge every part, not just the one that's picked.
    @Published var together = false
    private(set) var fps = 30.0
    var part: Part? { parts.indices.contains(picked) ? parts[picked] : nil }
    var range: ClosedRange<Double> { part?.range ?? 0...1 }
    var nudge: Int { part?.nudge ?? 0 }
    @Published var time = 0.0 { didSet { look() } }
    @Published var sound = false
    @Published private(set) var mine: CGImage?
    @Published private(set) var theirs: CGImage?
    private var work: Task<Void, Never>?
    private var looking: Task<Void, Never>?

    private var called: String?
    /// Keeps the file as camera 2, and changes nothing that plays.
    let second: Bool

    /// The file is another person's: their picture and their voice.
    let guest: Bool
    @Published var name = ""
    /// How loud this take and the file are, for guests, whose voice may not be in yours.
    private(set) var loud: [URL: [Float]] = [:]
    private(set) var theirLoud: [Float] = []

    init(_ edit: EditorModel, imported: [FootageClip] = [], second: Bool = false, guest: Bool = false) {
        self.edit = edit
        self.second = second
        self.guest = guest
        name = guest ? edit.guests.first { $0.pictures == nil && $0.name != Guest.unnamed }?.name ?? "" : ""
        let take = edit.take
        Task { likely = await Task.detached { Self.overlap(imported.filter { $0.file != take.movie } + (await Self.clips(near: [take.date])), take.date, take.length) }.value }
    }

    /// In Footage, or on a card, from about these times.
    nonisolated static func clips(near dates: [Date]) async -> [FootageClip] {
        var all = FootageLibrary.clips().filter { $0.file != nil && $0.take == nil && !$0.name.hasPrefix("REC_") }
        for file in Importer.videos(in: AppModel.cards()) where !all.contains(where: { $0.name == file.lastPathComponent }) {
            let filmed = await Importer.date(of: file)
            guard dates.contains(where: { abs(filmed.timeIntervalSince($0)) < 43200 }) else { continue }
            let length = (try? await AVURLAsset(url: file).load(.duration).seconds) ?? 0
            all.append(.init(id: file.path, name: file.lastPathComponent, filmed: filmed, imported: nil, length: length, camera: "On the card", file: file, drive: nil, picture: nil))
        }
        return all
    }

    /// Clocks can be a few minutes apart.
    nonisolated static func overlap(_ clips: [FootageClip], _ start: Date, _ length: Double, slack: Double = 180) -> [FootageClip] {
        clips.filter { c in
            guard let filmed = c.filmed?.timeIntervalSince(start) else { return false }
            return filmed < length + slack && filmed + c.length > -slack
        }
    }

    func use(_ url: URL, called name: String? = nil) {
        file = url
        called = name ?? url.lastPathComponent
        step = .listening
        work?.cancel()
        work = Task {
            do { try await listen(url) } catch {
                if !Task.isCancelled { step = .failed(error.localizedDescription) }
            }
        }
    }

    private func listen(_ url: URL) async throws {
        for _ in 0..<100 where edit.media == nil && edit.problem == nil { try await Task.sleep(for: .milliseconds(100)) }
        guard let media = edit.media else { throw TakeLibrary.Problem("This take couldn't be opened.") }
        // Everything recorded for this take, not just the first recording.
        let hosts = media.files(in: .init(start: 0, end: media.length)).compactMap(\.media) + Set(edit.timeline.parts).sorted().compactMap { media.fills[$0] }.filter { !$0.isFootage }
        // A guest who was on a call is in the call's sound, not in your mic.
        let calls = !guest ? [:] : hosts.reduce(into: [URL: URL]()) { out, host in
            out[host.movie] = edit.guests.lazy.filter { $0.pictures == nil }.flatMap { media.guestVoice($0, of: host, in: .init(start: 0, end: host.ownLength)) }.first.flatMap { EditMedia.wav(of: $0.media.movie) }
        }
        let guest = guest
        let found = try await Task.detached { () -> ([Part], Double, [URL: [Float]], [Float]) in
            let asset = AVURLAsset(url: url)
            guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw TakeLibrary.Problem("That isn't a video this Mac can open.") }
            let theirs = try await LineUp.loudness(of: url)
            guard !theirs.isEmpty else { throw TakeLibrary.Problem("That video has no sound, so there is nothing to line it up by.") }
            let length = try await video.load(.timeRange).end.seconds
            var out: [Part] = [], seen: Set<URL> = [], loud: [URL: [Float]] = [:]
            for host in hosts where host.hasVoice && seen.insert(host.movie).inserted {
                try Task.checkCancellation()
                let pauses = (Take.load(for: host.movie)?.segments ?? []).dropFirst().map(\.start)
                let mine = try await LineUp.loudness(of: calls[host.movie] ?? EditMedia.wav(of: host.movie) ?? host.movie)
                var pieces = LineUp.pieces(mine, theirs, pauses: pauses)
                if guest {
                    loud[host.movie] = mine
                    // Nothing of them in this take's sound: started together, until the person lines them up.
                    if !pieces.contains(where: { $0.offset != nil }) { pieces = pieces.map { .init(start: $0.start, end: $0.end, offset: 0, sure: false) } }
                }
                let made = pieces.enumerated().map { i, p in
                    let first = i == 0, last = i == pieces.count - 1
                    let start = max(p.start, -(p.offset ?? 0)), end = min(last ? host.ownLength : p.end, length - (p.offset ?? 0))
                    return Part(id: out.count + i, host: host.movie, start: first ? nil : p.start, end: last ? nil : p.end, range: start...max(end - 0.1, start + 0.1),
                                offset: end > start ? p.offset : nil, sure: p.sure)
                }
                if made.contains(where: { $0.offset != nil }) { out += made }
            }
            return (out, Double(try await video.load(.nominalFrameRate)), loud, theirs)
        }.cancellableValue
        try Task.checkCancellation()
        guard let first = found.0.firstIndex(where: { $0.offset != nil }) else {
            throw TakeLibrary.Problem("No match. The sound in that video isn't the sound in this take, or there's too little of it. Pick another file.")
        }
        parts = found.0
        fps = max(found.1, 1)
        (loud, theirLoud) = (found.2, found.3)
        sound = false
        together = false
        step = .found
        pick(first)
    }

    func pick(_ i: Int) {
        guard parts.indices.contains(i), parts[i].offset != nil else { return }
        picked = i
        time = (range.lowerBound + range.upperBound) / 2
    }

    private func place(_ p: Part) -> Double? { p.offset.map { $0 + Double(p.nudge) / fps } }

    /// For people.
    var summary: String {
        guard let part, let offset = place(part) else { return "" }
        if parts.count > 1 {
            let found = parts.filter { $0.offset != nil }.count
            return "Found \(found) of \(parts.count) parts by sound. Where you paused, your camera's video is skipped. " + (found < parts.count ? "A part with no match keeps the old picture." : "Click a part to check it.")
        }
        if guest, !part.sure { return "Your guest isn't heard in this take's sound, so this needs your eye. Drag their waveform until the two fit, or click Line up the clap." }
        let seconds = String(format: "%.2f seconds", abs(offset))
        let covers = "It covers \(clockText(range.lowerBound)) to \(clockText(range.upperBound))."
        return "Matched by sound. Your \(guest ? "guest's video" : "camera") started \(seconds) \(offset >= 0 ? "before" : "after") OpenCam. \(covers)"
    }

    /// The moment in each where somebody clapped, put together.
    func alignClap() {
        guard let part, let mine = loud[part.host], let offset = part.offset,
              let a = LineUp.clap(mine, from: part.range.lowerBound, to: part.range.upperBound), let b = LineUp.clap(theirLoud) else { return }
        parts[picked].nudge = Int(((b - a - offset) * fps).rounded())
        time = min(max(a, range.lowerBound), range.upperBound)
        look()
    }

    /// Their waveform was dragged this far to the right, in seconds.
    func slide(_ seconds: Double, from nudge: Int) {
        guard parts.indices.contains(picked) else { return }
        parts[picked].nudge = nudge - Int((seconds * fps).rounded())
        look()
    }

    /// What to draw of both around `time`: `count` bars across `seconds`.
    func waves(_ seconds: Double, _ count: Int) -> (mine: [Float], theirs: [Float]) {
        guard let part, let offset = place(part) else { return ([], []) }
        func bars(_ v: [Float], _ middle: Double) -> [Float] {
            let top = max(v.max() ?? 0, 1e-6), step = seconds * LineUp.rate / Double(count), from = (middle - seconds / 2) * LineUp.rate
            return (0..<count).map { i in
                let a = Int(from + Double(i) * step), b = max(a + 1, Int(from + Double(i + 1) * step))
                return a >= 0 && b <= v.count ? (v[a..<b].max() ?? 0) / top : 0
            }
        }
        return (bars(loud[part.host] ?? [], time), bars(theirLoud, time + offset))
    }

    /// Later in the camera's file, in frames.
    func move(_ frames: Int) {
        for i in parts.indices where i == picked || together { parts[i].nudge += frames }
        look()
    }

    private func look() {
        guard step == .found, let part, let file, let offset = place(part) else { return }
        looking?.cancel()
        let t = time, other = t + offset, shown = part.host
        looking = Task {
            async let a = Self.frame(shown, t)
            async let b = Self.frame(file, other)
            let (x, y) = await (a, b)
            guard !Task.isCancelled else { return }
            mine = x
            theirs = y
        }
    }

    private nonisolated static func frame(_ url: URL, _ t: Double) async -> CGImage? {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 900, height: 900)
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        return try? await maker.image(at: EditMedia.time(max(0, t))).image
    }

    func confirm(_ done: @escaping () -> Void) {
        guard step == .found, let file else { return }
        step = .copying
        let take = edit.take, name = called, all = parts.compactMap { p in place(p).map { EditorModel.Place(host: p.host.lastPathComponent, offset: $0, start: p.start, end: p.end) } }
        work = Task {
            do {
                let movie = try await Task.detached {
                    let there = await TakeLibrary.item(file)
                    guard file.deletingLastPathComponent().standardizedFileURL == take.folder.standardizedFileURL, there.imported else {
                        return try await Importer.bring(file, into: take.folder, partOf: take.name)
                    }
                    // Already imported into this project: it becomes a part of the take, and nothing is copied.
                    try Task.checkCancellation()
                    var own = try Edit.load(for: file)
                    own.partOf = take.name
                    try own.save(for: file)
                    return file
                }.cancellableValue
                try Task.checkCancellation()
                if guest {
                    let typed = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    try await edit.addGuest(with: movie, at: all, name: typed.isEmpty ? Guest.unnamed : typed)
                } else if second { try await edit.addSecondCamera(with: movie, at: all, from: name) } else { try await edit.replacePicture(with: movie, at: all, sound: sound, from: name) }
                done()
            } catch {
                if !Task.isCancelled { step = .failed(error.localizedDescription) }
            }
        }
    }

    func again() { step = .pick; file = nil; mine = nil; theirs = nil }

    func stop() {
        work?.cancel()
        looking?.cancel()
    }
}
