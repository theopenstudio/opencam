import AVFoundation
import Document
import Editing
import Interop
import Render
import SwiftUI

/// One recording on disk.
struct TakeItem: Identifiable, Equatable {
    var id: String { movie.path }
    let name: String  // REC_...
    // Where it is. Only `TakeLibrary.now` changes these.
    var movie: URL
    var wav: URL?
    /// nil is the Inbox.
    var project: String?
    var title: String
    let date: Date
    let length: Double
    let bytes: Int64
    let width: Int, height: Int
    let marks: [Mark]
    /// Cuts and stars, after editing.
    let cuts: Int, stars: Int
    /// Movies recorded into it.
    var parts: Set<String> = []
    /// Recordings that continue this one, in playback order.
    var more: [Edit.More] = []
    /// Movies it needs, now or after an undo. nil: unknown, so nothing may be thrown away.
    var needs: Set<String>?
    /// The take it was recorded into.
    var partOf: String?
    /// How many versions of it the person can go back to.
    var versions = 0
    /// Recordings in it that still need the file from a camera's card, and the camera files it has.
    var waiting: [Edit.More] = []
    var cameraFiles: Set<String> = []
    /// A camera file that was lined up as if the take had no pauses, by 1.7 to 1.9.
    var misfit: Timeline.Picture?
    /// Filmed somewhere else.
    var imported = false
    /// Split while recording, and the marks taken away then (kept, switched off).
    var splits: [Double] = []
    var removed: [Mark] = []
    /// Recorded in the Studio, or with a guest added, and the moments marked while recording.
    var podcast = false
    /// A quick screen recording: its main picture is the screen, and camera 2 is your face.
    var ofScreen = false
    var markers: [Double] = []

    /// When its edit was last saved. nil: never edited by a person or an AI, only recorded.
    var editedAt: Date?

    var progress = TakeProgress()
    var hasMeeting = false
    var hasFinishedVideo = false
    var hasCoveredPicture = false
    var removedSeconds = 0.0
    var stage: TakeStage {
        if progress.postedAt != nil { return .done }
        if progress.plan == .noEdit { return .noEdit }
        if progress.plan == .editing { return .editing }
        if hasFinishedVideo { return .edited }
        return editedAt == nil ? .recorded : .editing
    }

    var folder: URL { movie.deletingLastPathComponent() }
}

/// Every take under the recordings folder. Projects are `.ftc` folders in it. Ordinary folders hold older takes: by project, or by date for the Inbox.
@MainActor
final class TakeLibrary: ObservableObject {
    /// The folder for takes with no project, and what people see.
    nonisolated static let inbox = "Inbox", unsorted = "Unsorted"
    /// Takes Footage has on this Mac.
    @Published private(set) var footage: Set<String> = []
    var shownName: String { current ?? Self.unsorted }
    /// What the Cutting room lists: one project, or every take.
    var viewName: String { all ? Self.allTakes : shownName }
    nonisolated static let allTakes = "All Takes"

    @Published private(set) var takes: [TakeItem] = []
    @Published private(set) var projects: [String] = []
    nonisolated static let streamFolder = "Stream", screenFolder = "Screen recordings"
    nonisolated static let standardFolders = [screenFolder, streamFolder]

    /// Offer the built-ins even when empty. Only materialize packages when filing a take.
    nonisolated static func destinations(_ names: [String], excluding hidden: Set<String>) -> [String] {
        var result = names
        for name in standardFolders where !result.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            result.append(name)
        }
        return result.filter { !hidden.contains($0) }
    }

    /// Where new takes go, and which takes are listed. nil is the Inbox.
    @Published var current: String? = UserDefaults.standard.string(forKey: "project") {
        didSet { UserDefaults.standard.set(current, forKey: "project") }
    }
    /// The Cutting room lists every take, in every project. New takes still go to `current`.
    @Published var all = UserDefaults.standard.bool(forKey: "allTakes") {
        didSet { UserDefaults.standard.set(all, forKey: "allTakes") }
    }
    @Published var workflow = WorkflowScope.current
    @Published private(set) var pictures: [String: NSImage] = [:]

    @Published private(set) var root: URL
    private var asked: Set<String> = []
    private var reloads = 0

    init(root: URL = TakeLibrary.savedRoot) { self.root = root }

    nonisolated static var savedRoot: URL {
        UserDefaults.standard.string(forKey: "recordingsFolder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Recordings/Recorder")
    }

    /// Where takes go when `chosen` is picked. A folder with other things in it gets a folder of ours inside,
    /// so nothing else in it is mistaken for a take.
    nonisolated static func root(in chosen: URL, names: Set<String> = ["OpenCam", "Free the Cam", "Recorder"]) -> URL {
        let inside = (try? FileManager.default.contentsOfDirectory(at: chosen, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return names.contains(chosen.lastPathComponent) || inside.isEmpty ? chosen : chosen.appendingPathComponent("OpenCam")
    }

    func use(_ new: URL) {
        root = new
        places = [:]
        UserDefaults.standard.set(new.path, forKey: "recordingsFolder")
        current = nil
        takes = []
        projects = []
        reload()
    }

    /// The take being recorded, which has its own row.
    var live: String?

    /// Parts recorded into another take belong to that take.
    var projectTakes: [TakeItem] { all ? everyTake : shown(in: current) }
    var groups: [ShootGroup<TakeItem>] {
        let filtered = projectTakes.filter { workflow.keeps($0.stage, rating: $0.progress.rating) }
        return ShootGroup.organized(filtered, by: { $0.progress }, date: { $0.date })
    }
    var shown: [TakeItem] {
        let filtered = projectTakes.filter { workflow.keeps($0.stage, rating: $0.progress.rating) }
        guard filtered.contains(where: { $0.progress.pinned == true || $0.progress.stack != nil }) else { return filtered }
        return ShootGroup.organized(filtered, by: { $0.progress }, date: { $0.date }).flatMap(\.items)
    }

    func shown(in project: String?) -> [TakeItem] { listed { $0.project == project } }

    /// Every take in every project, newest first.
    var everyTake: [TakeItem] { listed { _ in true } }

    /// How many takes each project lists. The key for Unsorted is "".
    var counts: [String: Int] { Dictionary(grouping: everyTake) { $0.project ?? "" }.mapValues(\.count) }

    private func listed(_ keep: (TakeItem) -> Bool) -> [TakeItem] {
        let parts = Set(takes.flatMap(\.parts)), names = Set(takes.map(\.name))
        return takes.filter { take in
            keep(take) && take.name != live && !parts.contains(take.movie.lastPathComponent)
                && !(take.partOf.map { $0 != take.name && names.contains($0) } ?? false)
        }
    }

    /// Parts recorded into these takes that nothing plays and no undo brings back.
    func unused(in hosts: [String]) -> [TakeItem] { Self.unused(in: hosts, of: takes).filter { $0.name != live } }

    nonisolated static func unused(in hosts: [String], of takes: [TakeItem]) -> [TakeItem] {
        guard takes.allSatisfy({ $0.needs != nil }) else { return [] }
        let needed = takes.reduce(into: Set<String>()) { $0.formUnion($1.needs ?? []) }
        let names = Set(takes.map(\.name))
        return takes.filter { t in
            guard let host = t.partOf, host != t.name, names.contains(host), hosts.contains(host) else { return false }
            return !needed.contains(t.movie.lastPathComponent)
        }
    }

    func unusedInProject() -> [TakeItem] { unused(in: takes.filter { $0.project == current }.map(\.name)) }
    var bytes: Int64 { takes.filter { (all || $0.project == current) && $0.name != live }.reduce(0) { $0 + $1.bytes } }
    /// Where new takes go.
    var folder: URL { Package.url(current ?? Self.inbox, in: root).appendingPathComponent("media") }

    func reload() {
        reloads += 1
        let mine = reloads, root = root
        Task {
            let ((takes, projects), footage) = await Task.detached {
                Self.mendMoves(root)
                return (await Self.scan(root), FootageHandoff.names())
            }.value
            guard mine == reloads else { return }
            self.takes = takes
            if self.footage != footage { self.footage = footage }
            self.projects = projects
            if let current, !projects.contains(current), !Self.standardFolders.contains(current) { self.current = nil }
            loadPictures()
        }
    }

    nonisolated static func isDate(_ name: String) -> Bool {
        name.range(of: #"^\d{4}-\d\d-\d\d$"#, options: .regularExpression) != nil
    }

    nonisolated static func scan(_ root: URL) async -> ([TakeItem], [String]) {
        let fm = FileManager.default
        var takes: [TakeItem] = [], projects: [String] = []
        for folder in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                  folder.lastPathComponent != "Scripts" else { continue }
            let media = folder.pathExtension == Package.ext ? folder.appendingPathComponent("media") : folder
            let project = Self.project(of: media.appendingPathComponent("x.mov"))
            if let project, !projects.contains(project) { projects.append(project) }
            let files = (try? fm.contentsOfDirectory(at: media, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey])) ?? []
            for movie in files where isTake(movie) {
                takes.append(await read(movie, files, project))
            }
        }
        return (takes.sorted { $0.date > $1.date }, projects.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    /// nil is the Inbox.
    nonisolated static func project(of movie: URL) -> String? {
        if let name = Package.of(movie)?.deletingPathExtension().lastPathComponent { return name == inbox ? nil : name }
        let name = movie.deletingLastPathComponent().lastPathComponent
        return isDate(name) ? nil : name
    }

    nonisolated static func item(_ movie: URL) async -> TakeItem {
        let folder = movie.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return await read(movie, files, project(of: movie))
    }

    private nonisolated static func read(_ movie: URL, _ files: [URL], _ project: String?) async -> TakeItem {
        let name = movie.deletingPathExtension().lastPathComponent
        let wav = files.first { $0.lastPathComponent == name + ".WAV" }
        let take = Take.load(for: movie)
        let edit = try? Edit.load(for: movie), versions = try? FilmVersions.load(for: movie)
        let bytes = ([movie, wav].compactMap { $0 } + SceneFile.allScreenURLs(for: movie) + Guest.voiceURLs(for: movie) + PointerTrack.files(for: movie) + ChatTrack.files(for: movie)).reduce(Int64(0)) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var length = take?.duration ?? 0
        if length <= 0 { length = (try? await AVURLAsset(url: movie).load(.duration).seconds) ?? 0 }
        length += (edit?.more ?? []).reduce(0) { $0 + $1.length }
        let date = take?.startedAt ?? (try? movie.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        let timeline = edit?.timeline ?? Timeline(marks: take?.marks ?? [], splits: take?.splits ?? [], removed: take?.removed ?? [])
        let cameras = Set(Array((timeline.pictures ?? [:]).values.joined()).compactMap(\.from)).union(Array((timeline.angles ?? [:]).values.joined()).compactMap(\.from))
        var item = TakeItem(
            name: name, movie: movie, wav: wav, project: project,
            title: edit?.title ?? Self.plainTitle(date),
            date: date, length: length.isFinite ? length : 0, bytes: bytes,
            width: take?.video.width ?? 0, height: take?.video.height ?? 0, marks: take?.marks ?? [],
            cuts: timeline.cuts.filter { $0.on && $0.gone != true }.count, stars: timeline.stars.count,
            parts: Set((edit?.more ?? []).map(\.file) + timeline.files + timeline.guestFiles).subtracting([movie.lastPathComponent]),
            // A saved version needs its recordings as much as the edit does.
            needs: edit.flatMap { e in versions.map { e.files.union($0.files) } }, partOf: edit?.partOf,
            waiting: edit?.missing(movie.lastPathComponent) ?? [], cameraFiles: cameras,
            misfit: (take?.segments.count ?? 0) > 1 ? edit?.timeline?.pictures?[movie.lastPathComponent]?.last { $0.start == nil && $0.end == nil } : nil,
            imported: take?.camera == "Imported")
        // An edit that can be undone or redone is one somebody made. A new take's own settings are not.
        if let history = edit?.history, !history.past.isEmpty || !history.future.isEmpty {
            let file = TakeStore.url(for: movie) ?? Edit.url(for: movie)
            item.editedAt = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        item.hasCoveredPicture = Self.protectedPicture(edit)
        item.removedSeconds = timeline.removed(in: item.length).reduce(0) { $0 + $1.length }
        item.progress = (try? TakeProgress.load(for: movie)) ?? .init()
        item.hasMeeting = files.contains { $0.lastPathComponent == name + ".meeting.json" || $0.lastPathComponent == name + ".meeting.json.journal" }
        item.hasFinishedVideo = Exports.of(movie).contains { $0.isFinishedVideo }
        item.versions = versions?.versions.count ?? 0
        item.more = edit?.more ?? []
        item.splits = take?.splits ?? []
        item.removed = take?.removed ?? []
        item.podcast = take?.podcast == true
        item.ofScreen = take?.isOfScreen == true
        item.markers = take?.markers ?? []
        return item
    }

    // Raw previews cannot render masks. A failed read must never enable them.
    nonisolated static func protectedPicture(_ edit: Edit?) -> Bool {
        guard let edit else { return true }
        return edit.timeline?.blurs?.isEmpty == false || edit.timeline?.dark?.isEmpty == false ||
            edit.keys?.files.values.contains { $0.found.contains(where: \.isCovered) } == true
    }

    /// Keys were found or chosen in it: its picture is read again.
    func pictureAgain(_ movie: URL) {
        let blocked = Self.protectedPicture(try? Edit.load(for: movie))
        for index in takes.indices where takes[index].movie == movie {
            let id = takes[index].id
            asked.remove(id)
            pictures[id] = nil
            takes[index].hasCoveredPicture = blocked
        }
        loadPictures()
    }

    nonisolated static func plainTitle(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }

    private func loadPictures() {
        for take in takes where asked.insert(take.id).inserted {
            Task {
                let maker = AVAssetImageGenerator(asset: AVURLAsset(url: take.movie))
                maker.appliesPreferredTrackTransform = true
                maker.maximumSize = CGSize(width: 320, height: 320)
                maker.requestedTimeToleranceBefore = .positiveInfinity
                maker.requestedTimeToleranceAfter = .positiveInfinity
                let at = min(1, take.length / 2)
                if let read = try? await maker.image(at: CMTime(seconds: at, preferredTimescale: 600)), let image = KeyCovers.covered(read.image, movie: take.movie, at: [at, read.actualTime.seconds]) {
                    pictures[take.id] = NSImage(cgImage: image, size: .zero)
                } else {
                    asked.remove(take.id)
                }
            }
        }
    }

    // MARK: Changes. All throw a message for people.

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    static func checkName(_ raw: String, in root: URL) throws -> String {
        let name = ScriptFile.fileName(raw)
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { throw Problem("Type a name first.") }
        guard ![inbox, unsorted, "scripts"].map({ $0.lowercased() }).contains(name.lowercased()), !isDate(name) else {
            throw Problem("\(name) is taken. Pick another name.")
        }
        guard ![root.appendingPathComponent(name), Package.url(name, in: root)].contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw Problem("There is already a project called \(name).")
        }
        return name
    }

    @discardableResult func addProject(_ raw: String, open: Bool = true) throws -> String {
        let name = try Self.checkName(raw, in: root)
        try Package.create(Package.url(name, in: root))
        projects = (projects + [name]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if open { current = name }
        reload()
        return name
    }

    func renameProject(_ old: String, to raw: String) throws {
        let name = try Self.checkName(raw, in: root)
        // Its project folder, and the ordinary one if it has older takes.
        let fm = FileManager.default, packed = Package.url(name, in: root)
        let moves = [(Package.url(old, in: root), packed), (root.appendingPathComponent(old), root.appendingPathComponent(name))]
            .filter { fm.fileExists(atPath: $0.0.path) }
        var done: [(URL, URL)] = []
        let held = takes.filter { $0.project == old }
        do {
            for (from, to) in moves {
                try fm.moveItem(at: from, to: to)
                done.append((from, to))
            }
        } catch {
            for (from, to) in done { try? fm.moveItem(at: to, to: from) }
            throw error
        }
        if fm.fileExists(atPath: packed.path) { try Package.rename(packed, to: name) }
        for take in held {
            if let (from, to) = done.first(where: { take.movie.path.hasPrefix($0.0.path + "/") }) {
                remember(take.movie, URL(fileURLWithPath: to.path + take.movie.path.dropFirst(from.path.count)))
            }
        }
        projects = projects.map { $0 == old ? name : $0 }
        if current == old { current = name }
        reload()
    }

    func rename(_ take: TakeItem, to raw: String) throws {
        var edit = try Edit.load(for: take.movie)
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        edit.title = title.isEmpty ? nil : title
        try edit.save(for: take.movie)
        reload()
    }

    func review(_ selected: [TakeItem], change: (inout TakeProgress) -> Void) throws {
        for take in selected {
            guard FileManager.default.fileExists(atPath: take.movie.path) else { throw CocoaError(.fileNoSuchFile) }
            var progress = try TakeProgress.load(for: take.movie)
            let before = progress
            change(&progress)
            if before != progress { try progress.save(for: take.movie) }
            if let i = takes.firstIndex(where: { $0.id == take.id }) { takes[i].progress = progress }
        }
    }

    func setPosted(_ posted: Bool, for selected: [TakeItem]) throws {
        defer { reload() }
        for take in selected {
            guard FileManager.default.fileExists(atPath: take.movie.path) else { throw CocoaError(.fileNoSuchFile) }
            var progress = try TakeProgress.load(for: take.movie)
            if posted == (progress.postedAt != nil) { continue }
            progress.postedAt = posted ? Date() : nil
            try progress.save(for: take.movie)
            if let i = takes.firstIndex(where: { $0.id == take.id }) { takes[i].progress = progress }
        }
    }

    /// True: that is new. Only the mark beside the take changes.
    func setRough(_ rough: Bool, for take: TakeItem) -> Bool {
        guard FileManager.default.fileExists(atPath: take.movie.path), let was = try? TakeProgress.load(for: take.movie), (was.roughAt != nil) != rough,
              (try? TakeProgress.change(for: take.movie) { $0.roughAt = rough ? Date() : nil }) != nil else { return false }
        if let i = takes.firstIndex(where: { $0.id == take.id }) { takes[i].progress.roughAt = rough ? Date() : nil }
        return true
    }

    /// The video and everything made from it.
    nonisolated static func files(of movie: URL) throws -> [URL] {
        let name = movie.deletingPathExtension().lastPathComponent
        let folders = Package.of(movie).map { p in ["media", "takes", "exports", "cache"].map { p.appendingPathComponent($0) } } ?? [movie.deletingLastPathComponent()]
        return try folders.flatMap { folder in
            // The cache can be deleted at any time.
            try FileManager.default.fileExists(atPath: folder.path) ? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter {
                $0.lastPathComponent.hasPrefix(name + ".") || $0.lastPathComponent.hasPrefix(name + "_edit_v") || $0.lastPathComponent.hasPrefix(name + "_raw_v") || $0.lastPathComponent.hasPrefix(name + "_for-claude_v")
                    // In exports, also what other programs made from it, like a reel Claude made.
                    || (folder.lastPathComponent == "exports" && Exports.parse($0.lastPathComponent, take: name) != nil)
            } : []
        }
    }

    nonisolated static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func move(_ take: TakeItem, to project: String?) throws { try move([take], to: project) }

    /// Renames, never copies, so there is always exactly one of each file. All or nothing.
    @discardableResult func move(_ takes: [TakeItem], to project: String?) throws -> [Moved] {
        var plan: [Moved] = []
        for take in takes where take.project != project {
            // Older takes stay in ordinary folders.
            let package = Package.of(take.movie)
            let target = package == nil ? root.appendingPathComponent(project ?? Self.day(take.date)) : Package.url(project ?? Self.inbox, in: root)
            if package != nil { try Package.create(target) }
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            plan += try Self.files(of: take.movie).map { file in
                let place = package == nil ? target : target.appendingPathComponent(file.deletingLastPathComponent().lastPathComponent)
                return Moved(from: file, to: place.appendingPathComponent(file.lastPathComponent))
            }
        }
        try carryOut(plan)
        return plan
    }

    /// With what was made of a take since it moved, so nothing of it is left behind.
    func undo(_ moved: [Moved]) throws {
        var plan = moved.map { Moved(from: $0.to, to: $0.from) }
        func key(_ url: URL) -> String { url.pathComponents.suffix(3).joined(separator: "/") }
        var had = Set(plan.map { key($0.from) })
        for video in plan where video.from.pathExtension == "mov" && FileManager.default.fileExists(atPath: video.from.path) {
            guard Package.of(video.from) != nil, let home = Package.of(video.to) else { continue }
            for file in try Self.files(of: video.from) where had.insert(key(file)).inserted {
                let to = home.appendingPathComponent(file.deletingLastPathComponent().lastPathComponent).appendingPathComponent(file.lastPathComponent)
                if !FileManager.default.fileExists(atPath: to.path) { plan.append(.init(from: file, to: to)) }
            }
        }
        try carryOut(plan)
    }

    // MARK: Where a take is now

    /// Where the moves since the app opened left each video, by where it was. Kept at once, so whoever holds an old place can ask.
    private var places: [String: URL] = [:]

    nonisolated static func key(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        return path.hasPrefix("/private/") ? String(path.dropFirst(8)) : path
    }

    nonisolated static func same(_ a: URL, _ b: URL) -> Bool { key(a) == key(b) }

    func now(_ movie: URL) -> URL { places[Self.key(movie)] ?? movie }

    func now(_ take: TakeItem) -> TakeItem {
        let movie = now(take.movie)
        guard movie != take.movie else { return take }
        var take = take
        take.wav = take.wav.map { movie.deletingLastPathComponent().appendingPathComponent($0.lastPathComponent) }
        take.movie = movie
        take.project = Self.project(of: movie)
        return take
    }

    private func remember(_ from: URL, _ to: URL) {
        let was = Self.key(from)
        for (old, place) in places where Self.key(place) == was { places[old] = to }
        places[was] = to
        places[Self.key(to)] = nil
    }

    /// A project with nothing in it but what a new one has, gone. With anything else in it, it stays.
    func removeEmptyProject(_ name: String) {
        let fm = FileManager.default, found = folders(of: name)
        let empty = found.allSatisfy { folder in
            guard let inside = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return false }
            while let url = inside.nextObject() as? URL {
                let file = url.lastPathComponent, isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                if file == ".DS_Store" { continue }
                guard inside.level == 1, isFolder ? ["media", "takes", "exports", "cache"].contains(file) : file == "project.json" else { return false }
            }
            return true
        }
        guard empty else { return }
        for folder in found { try? fm.removeItem(at: folder) }
        projects.removeAll { $0 == name }
        if current == name { current = nil }
        reload()
    }

    /// The takes in the folder `movie` is in, as they are on disk this moment.
    nonisolated static func beside(_ movie: URL) async -> [TakeItem] {
        let files = (try? FileManager.default.contentsOfDirectory(at: movie.deletingLastPathComponent(), includingPropertiesForKeys: [.fileSizeKey, .creationDateKey])) ?? []
        var takes: [TakeItem] = []
        for video in files where isTake(video) { takes.append(await read(video, files, project(of: video))) }
        return takes
    }

    private nonisolated static func isTake(_ file: URL) -> Bool {
        file.pathExtension == "mov" && !file.lastPathComponent.contains("_edit_v") && !SceneFile.isScreenFile(file.lastPathComponent)
    }

    private func carryOut(_ plan: [Moved]) throws {
        guard !plan.isEmpty else { return }
        for file in plan where FileManager.default.fileExists(atPath: file.to.path) {
            throw Problem("\(file.to.lastPathComponent) is already in that project.")
        }
        // If the Mac stops halfway, the next start puts everything back.
        let note = Self.moving(root)
        try JSONEncoder().encode(plan).write(to: note, options: .atomic)
        var done: [Moved] = []
        do {
            for file in plan {
                try FileManager.default.createDirectory(at: file.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: file.from, to: file.to)
                done.append(file)
            }
        } catch {
            for file in done { try? FileManager.default.moveItem(at: file.to, to: file.from) }
            try? FileManager.default.removeItem(at: note)
            throw error
        }
        try? FileManager.default.removeItem(at: note)
        for file in plan where file.to.pathExtension == "mov" { remember(file.from, file.to) }
        reload()
    }

    nonisolated static func moving(_ root: URL) -> URL { root.appendingPathComponent(".moving.json") }

    /// Puts back files from a move that never finished.
    nonisolated static func mendMoves(_ root: URL) {
        let fm = FileManager.default, note = moving(root)
        // A move that is happening now is over in an instant, on the main thread. This is one from an earlier run.
        guard let made = try? fm.attributesOfItem(atPath: note.path)[.modificationDate] as? Date, Date().timeIntervalSince(made) > 30,
              let plan = try? JSONDecoder().decode([Moved].self, from: Data(contentsOf: note)) else { return }
        for file in plan where fm.fileExists(atPath: file.to.path) && !fm.fileExists(atPath: file.from.path) { try? fm.moveItem(at: file.to, to: file.from) }
        if plan.allSatisfy({ fm.fileExists(atPath: $0.from.path) }) { try? fm.removeItem(at: note) }
    }

    /// A project's folder, and the ordinary one if it has older takes.
    func folders(of project: String?) -> [URL] {
        let all = [Package.url(project ?? Self.inbox, in: root)] + (project.map { [root.appendingPathComponent($0)] } ?? [])
        return all.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The whole project, to the Trash.
    func trashProject(_ name: String) throws -> [Moved] {
        var moved: [Moved] = []
        for folder in folders(of: name) {
            var to: NSURL?
            do { try FileManager.default.trashItem(at: folder, resultingItemURL: &to) } catch {
                try? Self.putBack(moved)
                throw error
            }
            if let to { moved.append(.init(from: folder, to: to as URL)) }
        }
        if current == name { current = nil }
        reload()
        return moved
    }

    /// Selects one more or one less, or everything from `from` to it.
    nonisolated static func pick(_ id: String, in all: [String], picked: Set<String>, from: String?, range: Bool) -> (Set<String>, String?) {
        if range, let a = from.flatMap({ all.firstIndex(of: $0) }), let b = all.firstIndex(of: id) {
            return (picked.union(all[min(a, b)...max(a, b)]), from)
        }
        return (picked.symmetricDifference([id]), id)
    }

    nonisolated static func trashQuestion(_ takes: [TakeItem]) -> String {
        takes.count == 1 ? "Are you sure you want to delete \u{201C}\(takes[0].title)\u{201D}?" : "Are you sure you want to delete \(takes.count) takes?"
    }

    nonisolated static func trashDetails(_ takes: [TakeItem], size: String) -> String {
        let one = takes.count == 1
        let names = one ? "" : takes.prefix(6).map(\.title).joined(separator: "\n") + (takes.count > 6 ? "\nand \(takes.count - 6) more" : "") + "\n\n"
        return names + "\(one ? "It goes" : "They go") to the Trash, and you can put \(one ? "it" : "them") back. Emptying the Trash frees \(size)."
    }

    func trash(_ take: TakeItem) throws {
        var moved: [Moved] = []
        try Self.trash(take.movie, &moved)
        reload()
    }

    nonisolated static var cache: URL { Caches.folder }

    /// The cleaned voice and the transcript, kept so they are only made once.
    nonisolated static func cached(_ movie: URL, in cache: URL) -> [URL] {
        let name = movie.deletingPathExtension().lastPathComponent
        return ((try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix(name + "-") || $0.lastPathComponent.hasPrefix(name + ".guest-") }
    }

    /// Parts that were recorded into a take and that no other take plays. They go when it goes.
    nonisolated static func parts(of take: TakeItem, in takes: [TakeItem]) -> [TakeItem] {
        let others = takes.filter { $0.id != take.id }
        let parts = others.filter { $0.partOf == take.name }
        let staying = others.filter { o in !parts.contains { $0.id == o.id } }
        guard staying.allSatisfy({ $0.needs != nil }) else { return [] }
        let needed = staying.reduce(into: Set<String>()) { $0.formUnion($1.needs ?? []) }
        return parts.filter { !needed.contains($0.movie.lastPathComponent) }
    }

    nonisolated static func size(_ files: [URL]) -> Int64 {
        files.reduce(0) { sum, file in
            let inside = FileManager.default.enumerator(at: file, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
            return sum + ([file] + inside).reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
    }

    struct Moved: Codable { let from: URL, to: URL }

    /// A video and everything made from it.
    nonisolated static func trash(_ movie: URL, _ moved: inout [Moved], cache: URL = cache) throws {
        for file in try files(of: movie) + cached(movie, in: cache) {
            var to: NSURL?
            try FileManager.default.trashItem(at: file, resultingItemURL: &to)
            if let to { moved.append(.init(from: file, to: to as URL)) }
        }
    }

    /// Never over a file that is there now.
    nonisolated static func putBack(_ moved: [Moved]) throws {
        for file in moved {
            do { try FileManager.default.moveItem(at: file.to, to: file.from) } catch {
                throw Problem("Could not put \(file.from.lastPathComponent) back: \(error.localizedDescription) It is here: \(file.to.path)")
            }
        }
    }
}

extension AppModel {
    /// Keep historical room packages in All Takes. Only occupied rooms are filing targets.
    var filingProjects: [String] {
        let hidden = Set(rooms.all.map(\.name)).subtracting(rooms.live.map(\.name))
        return TakeLibrary.destinations(library.projects, excluding: hidden)
    }
}
