import AppKit
import Document
import Foundation
import Interop
import Render
import Transcription

/// The rooms the Library has. A sidebar shows one row for each.
enum LibraryPlace: String, CaseIterable, Identifiable {
    case all, broll, finished, photos

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All footage"
        case .broll: return "B-roll"
        case .finished: return "Finished videos"
        case .photos: return "Photos"
        }
    }

    var icon: String {
        switch self {
        case .all: return "film.stack"
        case .broll: return "rectangle.on.rectangle"
        case .finished: return "checkmark.rectangle"
        case .photos: return "photo.on.rectangle"
        }
    }

    /// Its entry in the help catalog.
    var help: String {
        switch self {
        case .all: return "The Library"
        case .broll: return "B-roll room"
        case .finished: return "Finished videos"
        case .photos: return "Photos"
        }
    }
}

/// A video exported from a take.
struct FinishedVideo: Identifiable, Equatable {
    var id: String { video.path }
    let video: URL
    let take: TakeItem
    let export: Export

    var title: String { export.title ?? take.title }
}

/// Which clips to show, of the ones that match the words.
struct LibraryFilter: Equatable {
    enum Sort: String, CaseIterable {
        case newest, oldest, longest
        var label: String { self == .newest ? "Newest first" : self == .oldest ? "Oldest first" : "Longest first" }
    }

    /// nil: every section. "" is the clips that are in none.
    var section: String?
    var place: String?, camera: String?, status: String?
    var unused = false

    /// A status for clips that nobody sorted yet.
    static let unsorted = "none"

    func keeps(_ c: LibraryClip) -> Bool {
        if let section, section.isEmpty ? !c.sections.isEmpty : !c.sections.contains(section) { return false }
        if let place, c.place != place { return false }
        if let camera, c.camera != camera { return false }
        if let status, (c.status ?? Self.unsorted) != status { return false }
        return !unused || c.usedIn.isEmpty
    }

    static func sorted(_ hits: [LibrarySearch.Hit], _ sort: Sort) -> [LibrarySearch.Hit] {
        // Same order every time when two are the same.
        func before(_ a: LibraryClip, _ b: LibraryClip) -> Bool {
            let x = a.filmed ?? .distantPast, y = b.filmed ?? .distantPast
            if sort == .longest, a.length != b.length { return a.length > b.length }
            return x == y ? a.id < b.id : sort == .oldest ? x < y : x > y
        }
        return hits.sorted { before($0.clip, $1.clip) }
    }
}

/// Asked before anything is moved or deleted. Only its button can make it happen.
struct LibraryQuestion: Identifiable {
    let id = UUID()
    let title: String
    let lines: [String]
    /// What it is about, one by one.
    let items: [String]
    let total: String
    let button: String
    var red = true
    let run: @MainActor (PersonConfirmed) async throws -> String
}

/// What the Library shows, and everything that can be done in it. Footage is only ever reached through its command.
@MainActor
final class LibraryModel: ObservableObject {
    enum State: Equatable {
        case empty, loading, ready
        /// No Footage on this Mac: your own takes are the library.
        case alone
    }

    static let broll = "B-roll"
    nonisolated static let statuses = [("edit", "Need to edit"), ("later", "For later"), ("storage", "For storage")]
    nonisolated static func statusName(_ s: String) -> String { statuses.first { $0.0 == s }?.1 ?? "Not sorted" }

    /// The room on screen. nil: none. Goes when the sidebar has the rooms.
    @Published private(set) var shown: LibraryPlace?

    @Published private(set) var state = State.empty
    @Published private(set) var list = LibraryList()
    /// Clips Claude is describing again.
    @Published private(set) var writing: [String] = []
    /// The page that opens next starts with the cursor in the title.
    @Published var wantsTitle = false
    /// Also the ones on a drive that isn't plugged in. Screens use `photos`.
    @Published private var allPhotos: [LibraryPhoto] = []
    @Published private(set) var finished: [FinishedVideo] = []
    @Published private(set) var drives: [LibraryDrive] = []
    @Published private(set) var now = FootageNow()
    @Published private(set) var ideas: [FootageIdea] = []
    /// What was said, by clip.
    @Published private(set) var said: [String: [SaidLine]] = [:]
    private var plainSaid: [String: [String]] = [:]
    /// Why the list may be out of date, or empty.
    @Published private(set) var trouble: String?
    /// Footage is too old for what this room can do.
    @Published private(set) var isOld = false
    /// A change is being made.
    @Published private(set) var busy: String?
    /// How the last change went. Goes away by itself.
    @Published private(set) var told: String?
    /// What went wrong with the last change. Stays until it is closed.
    @Published var problem: String?
    @Published var question: LibraryQuestion?
    /// OpenCam owns takes and asks its usual Trash question for them.
    var askTrashTakes: (([TakeItem]) -> Void)?
    var setPosted: ((Bool, [TakeItem]) -> Void)?

    /// The archive that is open. nil: none, and nothing from one is listed.
    @Published private(set) var inside: String?
    @Published var query = "" { didSet { if query != oldValue { pickNone(); look() } } }
    @Published var filter = LibraryFilter() { didSet { if filter != oldValue { pickNone() } } }
    @Published var workflow = WorkflowScope.current { didSet { if workflow != oldValue { pickNone() } } }
    @Published var finishedWorkflow = WorkflowScope.current
    @Published var sort = LibraryFilter.Sort.newest
    /// Clips that match the words, in no order.
    @Published private(set) var hits: [LibrarySearch.Hit] = [] {
        didSet { trimSelection() }
    }

    /// The clip that is open, and where to start it.
    @Published private(set) var open: String?
    private(set) var start: Double?
    @Published private(set) var picked: Set<String> = []
    private var pickedFrom: String?
    @Published var showsDrives = false
    /// The finished video that is playing.
    @Published private(set) var watching: FinishedVideo?
    /// The photo that is shown large.
    @Published private(set) var photo: String?
    let player = LibraryPlayer()
    private var following: Task<Void, Never>?
    /// What is picked for the takes on a card: true keeps one.
    @Published var choices: [String: Bool] = [:]
    /// The take on a card that K and D are about.
    @Published var choosing: String?
    /// The card whose takes are on screen to choose from.
    @Published private(set) var card: String?
    /// "Not now" was clicked for these takes.
    private var putOff: [String: Set<String>] = [:]

    /// Cards and drives that were plugged in, until the person closes the line about them.
    @Published private(set) var arrived: [String] = []
    /// How many new clips each had when it was plugged in.
    @Published private(set) var arrivedNew: [String: Int] = [:]
    /// Plugged in while a take was being recorded.
    private(set) var waiting: [String] = []

    private let find: () -> FootageAsking?
    private let old: () async -> [FootageClip]
    private let patience: Double
    @Published private var takes: [TakeItem] = []
    /// Clips that AI made for jobs. They stay with their job, and are B-roll here like any other.
    @Published private(set) var made: [LibraryClip] = []
    /// This Footage can't keep which videos a clip is in.
    private var noUses = false
    private var usesWork: Task<Void, Never>?
    private var loading: Task<Void, Never>?, looking: Task<Void, Never>?, finding: Task<Void, Never>?
    private var loads = 0, toldCount = 0

    /// `find` is asked each time, so a Footage that is installed while the app runs is found.
    /// `old` lists the clips of a Footage from before `footage clips`.
    init(find: @escaping () -> FootageAsking? = { FootageTool() }, old: @escaping () async -> [FootageClip] = { await Task.detached { FootageLibrary.clips() }.value }, patience: Double = 30) {
        self.find = find
        self.old = old
        self.patience = patience
    }

    private var footage: FootageRoom? { find().map { FootageRoom($0, patience: patience) } }

    // MARK: Reading

    /// Keeps the counts and the drive line right, from the start of the app: often while something is being copied,
    /// seldom when nothing is, and never while something is recorded.
    func follow(busy: @escaping @MainActor () -> Bool) {
        guard following == nil else { return }
        following = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            while !Task.isCancelled, let self {
                if !busy() {
                    if self.state == .empty { self.reload() } else if NSApp.isActive || self.now.importing { await self.checkNow() }
                }
                try? await Task.sleep(for: .seconds(self.now.importing ? 2 : 10))
            }
        }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if !busy() { Task { await self?.checkNow() } } }
            }
        }
    }

    /// Without Footage there is no B-roll and there are no photos, so those rooms have no row.
    func has(_ place: LibraryPlace) -> Bool { state != .alone || place == .all || place == .finished || place == .broll && !made.isEmpty }

    /// Every clip, also the ones that stay on a card, and the ones on a drive that isn't plugged in. Screens show `here`.
    var clips: [LibraryClip] { list.clips + list.elsewhere + made }

    // MARK: Archives, and drives that aren't plugged in

    /// A drive that stands apart from the clips: an archive, or anything that isn't plugged in.
    struct Apart: Identifiable, Equatable {
        var id: String { name }
        let name: String, kind: String
        /// How much is on it. nil: it isn't plugged in, so it can't be opened and nothing about what is on it shows.
        let count: Int?
        var isCard: Bool { kind == "Camera card" }
    }

    /// What is on this Mac and on the drives that are plugged in. An archive is never part of it.
    var here: [LibraryClip] { seen(in: nil) }
    /// What the room on screen lists: the same, or what is in the archive that is open.
    var listed: [LibraryClip] { seen(in: inside) }
    /// The photos the room on screen lists.
    var photos: [LibraryPhoto] { photos(in: inside) }

    private func seen(in archive: String?) -> [LibraryClip] { clips.filter { Self.archive($0) == archive && !isOut($0) } }
    private func photos(in archive: String?) -> [LibraryPhoto] { allPhotos.filter { self.archive($0) == archive && !isOut($0) } }

    /// The archive something is in. nil: it isn't in one.
    nonisolated static func archive(_ c: LibraryClip) -> String? { c.place == "archive" ? c.drive ?? "Archive" : nil }
    private func archive(_ p: LibraryPhoto) -> String? { !p.waiting && p.drive != now.libraryName && p.drive == now.archiveName ? p.drive : nil }

    /// Its drive isn't plugged in. A small copy on this Mac doesn't change that.
    func isOut(_ c: LibraryClip) -> Bool { Self.isOut(c, now) }
    nonisolated static func isOut(_ c: LibraryClip, _ now: FootageNow) -> Bool { !c.isMade && isOut(c.drive, c.file, c.place, now) }
    private func isOut(_ p: LibraryPhoto) -> Bool { !p.waiting && Self.isOut(p.drive, p.file, "", now) }

    nonisolated private static func isOut(_ drive: String?, _ file: URL?, _ place: String, _ now: FootageNow) -> Bool {
        guard let drive else { return false }
        // What is plugged in isn't known yet, or this Footage can't say.
        guard now.libraryName != nil || now.archiveName != nil || !now.cards.isEmpty else { return file == nil }
        let known = [(now.libraryName, now.libraryIn), (now.archiveName, now.archiveIn)].filter { $0.0 == drive }
        if !known.isEmpty { return !known.contains { $0.1 } }
        return place == "card" ? !now.cards.contains(drive) : file == nil
    }

    /// The drives to show beside what a room lists. None while an archive is open.
    func apart(_ place: LibraryPlace) -> [Apart] {
        guard inside == nil else { return [] }
        var found: [(name: String, place: String, isOut: Bool)] = []
        switch place {
        case .all, .broll: found = clips.filter { place == .all || $0.sections.contains(Self.broll) }.filter { Self.archive($0) != nil || isOut($0) }.map { (Self.archive($0) ?? $0.drive ?? "", $0.place, isOut($0)) }
        case .photos: found = allPhotos.filter { archive($0) != nil || isOut($0) }.map { ($0.drive ?? "", archive($0) == nil ? "library" : "archive", isOut($0)) }
        case .finished: break
        }
        return Dictionary(grouping: found, by: \.name).map { name, all in
            let place = all[0].place, open = all.count { !$0.isOut }
            return Apart(name: name, kind: place == "archive" ? "Archive" : place == "library" ? "Library drive" : place == "card" ? "Camera card" : "Drive", count: open == 0 ? nil : open)
        }
        .sorted { ($0.kind == "Archive" ? 0 : 1, $0.name) < ($1.kind == "Archive" ? 0 : 1, $1.name) }
    }

    /// Goes into an archive that is plugged in. Nothing happens with one that isn't.
    func openArchive(_ name: String) {
        guard isOpenable(name) else { return }
        go(inside: name)
    }

    func closeArchive() { if inside != nil { go(inside: nil) } }

    private func isOpenable(_ name: String) -> Bool { !seen(in: name).isEmpty || !photos(in: name).isEmpty }

    private func go(inside new: String?) {
        (inside, query, filter) = (new, "", LibraryFilter())
        (picked, pickedFrom) = ([], nil)
        look()
    }

    var hasFootage: Bool { state != .alone }
    func clip(_ id: String?) -> LibraryClip? { id.flatMap { id in clips.first { $0.id == id } } }

    func count(_ place: LibraryPlace) -> Int {
        switch place {
        case .all: return here.count
        case .broll: return here.count { $0.sections.contains(Self.broll) }
        case .finished: return finished.count
        case .photos: return photos(in: nil).count
        }
    }

    /// Your own takes changed.
    func use(_ new: [TakeItem]) {
        let new = new.filter { $0.partOf == nil }
        guard new != takes else { return }
        takes = new
        trimSelection()
        if state == .alone { showTakes() }
        findFinished()
    }

    func use(made new: [LibraryClip]) {
        guard new != made else { return }
        made = new
        tidy()
        look()
    }

    // MARK: Over a take

    /// The file behind a clip, for the preview or for an export. An export gets only the original, and reads the list once more, since its drive may have been plugged in a moment ago.
    func source(_ id: String, original: Bool) async -> LayerSource {
        if state == .empty { reload() }
        // A take that opens doesn't wait long. An export can.
        for _ in 0..<(original ? 600 : 80) where state == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        func here(_ url: URL?) -> URL? { url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
        if original, here(clip(id)?.file) == nil, let new = try? await footage?.list() {
            list = new
            look()
        }
        guard let clip = clip(id) else {
            if state == .alone { return .missing("It is in your footage library, and Footage isn't on this Mac.") }
            if state == .loading { return .missing("Your footage is still being read. Look again in a moment.") }
            return .missing(trouble == nil ? "It isn't in your footage library any more. Swap it for another clip, or delete it." : "Footage's list could not be read. Try again.")
        }
        let file = here(clip.file)
        if original { return file.map { .file($0, small: false) } ?? .missing("Plug in \(clip.drive ?? "the drive its original is on"), then export again.") }
        // The small one plays more smoothly.
        if let small = here(clip.preview) { return .file(small, small: small != clip.file) }
        return file.map { .file($0, small: false) } ?? .missing("Plug in \(clip.drive ?? "its drive") to see it here.")
    }

    /// Keeps Used in right: these are the library's clips that lie over this video now. An older Footage can't keep it, and nothing else changes then.
    func uses(_ video: String, title: String, _ wanted: Set<String>) {
        guard state == .ready, trouble == nil, !isOld, !noUses else { return }
        let before = usesWork
        usesWork = Task {
            await before?.value
            guard !noUses, let footage else { return }
            let all = list.clips + list.elsewhere
            let on = all.filter { wanted.contains($0.id) && !$0.usedBy.contains(video) }.map(\.id), off = all.filter { !wanted.contains($0.id) && $0.usedBy.contains(video) }.map(\.id)
            do {
                if !on.isEmpty { try await footage.used(on, in: video, title: title, true); mark(on, video, title, true) }
                if !off.isEmpty { try await footage.used(off, in: video, title: title, false); mark(off, video, title, false) }
            } catch FootageTrouble.old { noUses = true } catch {
                // Looked at again the next time the take is opened or changed.
            }
        }
    }

    private func mark(_ ids: [String], _ video: String, _ title: String, _ on: Bool) {
        var stale = false
        func set(_ c: inout LibraryClip) {
            guard ids.contains(c.id), c.usedBy.contains(video) != on else { return }
            if on {
                c.usedBy.insert(video)
                c.usedIn.append(title)
            } else {
                c.usedBy.remove(video)
                if let i = c.usedIn.firstIndex(where: { $0 == title }) { c.usedIn.remove(at: i) } else { stale = true }
            }
        }
        for i in list.clips.indices { set(&list.clips[i]) }
        for i in list.elsewhere.indices { set(&list.elsewhere[i]) }
        // It was called something else when it was put there.
        if stale { reload() } else { look() }
    }

    /// The video a clip is, when it is one of your own takes.
    func matchesWorkflow(_ clip: LibraryClip) -> Bool {
        let item = take(clip)
        return workflow.keeps(item?.stage, rating: item?.progress.rating)
    }

    func take(_ clip: LibraryClip) -> TakeItem? { clip.take.flatMap { name in takes.first { $0.name == name } } }

    /// Multiple filed copies of one recording refer to the same take.
    func workflowTakes(_ clips: [LibraryClip]) -> [TakeItem] {
        let found = clips.compactMap(take)
        guard found.count == clips.count else { return [] }
        let ids = Set(found.map(\.id))
        return takes.filter { ids.contains($0.id) }
    }

    /// Only the original can play all of its recorded parts. A filed copy is a file of its own.
    func originalTake(_ clip: LibraryClip) -> TakeItem? {
        takes.first { $0.name == clip.take && $0.movie == clip.file }
    }

    func reload() {
        loads += 1
        let mine = loads
        loading?.cancel()
        if state == .empty { state = .loading }
        loading = Task { await load(mine) }
        findFinished()
    }

    /// For tests: everything that was asked for is here.
    func settle() async {
        while let task = loading { await task.value; if loading == task { break } }
        await finding?.value
        await looking?.value
        await usesWork?.value
    }

    private func load(_ mine: Int) async {
        guard let footage else {
            state = .alone
            (trouble, isOld, now, drives, allPhotos, ideas) = (nil, false, FootageNow(), [], [], [])
            return showTakes()
        }
        var new = LibraryList()
        do {
            new = try await footage.list()
            (trouble, isOld) = (nil, !new.full)
        } catch FootageTrouble.old {
            let names = await old()
            new.clips = names.map(Self.clip)
            (trouble, isOld) = (nil, true)
        } catch {
            guard mine == loads, !Task.isCancelled else { return }
            trouble = "Could not read Footage's list. " + error.localizedDescription
            // What was here stays. With nothing here, your own takes are better than an empty room.
            if list == LibraryList() { showTakes() }
            state = .ready
            return
        }
        guard mine == loads, !Task.isCancelled else { return }
        list = new
        state = .ready
        tidy()
        look()
        guard new.full else { return }
        async let words = footage.transcripts(), pictures = footage.photos(), all = footage.drives(), notes = footage.ideas()
        let (w, p, d, n) = (try? await words, try? await pictures, try? await all, try? await notes)
        guard mine == loads, !Task.isCancelled else { return }
        if let w { hear(w) }
        if let p { allPhotos = p }
        if let d { take(d) }
        if let n { ideas = n }
        tidy()
        look()
    }

    private func hear(_ new: [String: [SaidLine]]) {
        said = new
        plainSaid = new.mapValues { $0.map { LibrarySearch.plain($0.text) } }
    }

    private func take(_ d: ([LibraryDrive], FootageNow)) {
        drives = d.0
        now = d.1
        for name in arrived where arrivedNew[name] == nil {
            if let found = drives.first(where: { $0.name == name && $0.role == .card }) {
                arrivedNew[name] = found.takes.count { [.new, .queued].contains($0.status) }
            }
        }
        offerTakes()
    }

    /// What is plugged in and what an import is doing. Reads the list again when an import ends, or when a drive came or went.
    func checkNow() async {
        guard state == .ready, !isOld, let footage, let new = try? await footage.now() else { return }
        let was = now
        guard new != was else { return }
        now = new
        // A drive that was pulled out takes its clips with it at once.
        tidy()
        look()
        if was.importing && !new.importing || (was.libraryIn, was.archiveIn) != (new.libraryIn, new.archiveIn) || was.cards != new.cards { reload() }
    }

    nonisolated private static func clip(_ c: FootageClip) -> LibraryClip {
        var out = LibraryClip(id: c.id)
        (out.name, out.take, out.drive, out.file, out.filmed) = (c.name, c.take, c.drive, c.file, c.filmed)
        (out.length, out.camera, out.picture, out.preview) = (c.length, c.camera, c.picture, c.preview)
        return out
    }

    /// Your own takes as clips, with the words of the ones that have a transcript.
    private func showTakes() {
        list = LibraryList()
        list.clips = takes.map { t in
            var c = LibraryClip(id: t.id)
            (c.name, c.take, c.place, c.file, c.filmed) = (t.movie.lastPathComponent, t.name, "recorder", t.movie, t.date)
            (c.length, c.size, c.title) = (t.length, t.bytes, t.title)
            return c
        }
        tidy()
        look()
        let wavs = takes.compactMap { t in t.wav.map { (t.id, $0) } }
        Task {
            let words = await Task.detached { Dictionary(uniqueKeysWithValues: wavs.compactMap { id, wav in Transcript.saved(for: wav).map { (id, Self.lines($0)) } }) }.value
            guard state == .alone || trouble != nil else { return }
            hear(words)
            for i in list.clips.indices { list.clips[i].hasTranscript = words[list.clips[i].id]?.isEmpty == false }
            look()
        }
    }

    /// Words as lines: a new one after a pause, the end of a sentence, or a dozen words.
    nonisolated static func lines(_ words: [Word]) -> [SaidLine] {
        var out: [SaidLine] = [], now: [Word] = []
        func close() {
            if let first = now.first, let last = now.last { out.append(.init(start: first.start, end: last.end, text: now.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " "))) }
            now = []
        }
        for word in words {
            if let last = now.last, word.start - last.end > 0.8 || now.count >= 14 || last.text.last.map({ ".?!".contains($0) }) == true && now.count >= 4 { close() }
            now.append(word)
        }
        close()
        return out
    }

    /// Nothing points at a clip that is gone.
    private func tidy() {
        if let name = inside, !isOpenable(name) { inside = nil }
        let listed = listed
        picked.formIntersection(Set(listed.map(\.id) + photos.map(\.id)))
        if let id = open, clip(id).map(isOut) ?? true { closeAll() }
        if let s = filter.section, !s.isEmpty, !listed.contains(where: { $0.sections.contains(s) }) { filter.section = nil }
    }

    private func findFinished() {
        let takes = takes
        finding = Task {
            let found = await Task.detached { Self.finished(of: takes) }.value
            if takes == self.takes, found != finished { finished = found }
        }
    }

    var visibleFinished: [FinishedVideo] {
        let words = query.lowercased().split(separator: " ")
        return finished.filter { v in
            finishedWorkflow.keeps(v.take.stage) && words.allSatisfy { "\(v.title) \(v.take.title) \(v.export.label)".lowercased().contains($0) }
        }
    }

    /// Videos made from takes, newest first. A raw package or a folder for Claude is not a finished video.
    nonisolated static func finished(of takes: [TakeItem]) -> [FinishedVideo] {
        takes.flatMap { take in
            Exports.of(take.movie).filter(\.isFinishedVideo).flatMap { export in
                export.videos.filter { $0.pathExtension.lowercased() != "m4a" }.map { FinishedVideo(video: $0, take: take, export: export) }
            }
        }
        .sorted { ($0.export.date, $1.id) > ($1.export.date, $0.id) }
    }

    // MARK: Finding

    /// Searches away from the main thread, a moment after the last letter.
    private func look() {
        looking?.cancel()
        let query = query, clips = listed, said = said, plain = plainSaid
        if LibrarySearch.words(query).isEmpty { return hits = clips.map { .init(clip: $0, moment: nil) } }
        looking = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            var found = await Task.detached { LibrarySearch.find(query, in: clips, said: said, plainSaid: plain) }.value
            // An older Footage keeps its transcripts to itself, but it can search them.
            if isOld, let footage, let more = try? await footage.moments(query) {
                found = clips.compactMap { c in
                    if let m = more[c.id] { return .init(clip: c, moment: m) }
                    return found.first { $0.clip.id == c.id }
                }
            }
            guard !Task.isCancelled, query == self.query else { return }
            hits = found
        }
    }

    /// The clips a room shows, in order.
    func rows(_ place: LibraryPlace, asSources: Bool = false) -> [LibrarySearch.Hit] {
        var rows = inRoom(place).filter { filter.keeps($0.clip) }
        if place == .all, !asSources { rows = rows.filter { matchesWorkflow($0.clip) } }
        if !asSources {
            rows = rows.map { hit in
                guard let take = originalTake(hit.clip), !take.more.isEmpty else { return hit }
                var clip = hit.clip
                clip.length = take.length
                return .init(clip: clip, moment: hit.moment)
            }
        }
        let sorted = LibraryFilter.sorted(rows, sort)
        if place == .all && !asSources && sort == .newest { return groups(sorted).flatMap(\.items) }
        return sorted
    }

    func groups(_ rows: [LibrarySearch.Hit]) -> [ShootGroup<LibrarySearch.Hit>] {
        ShootGroup.organized(rows, by: { take($0.clip)?.progress }, date: { $0.clip.filmed })
    }

    private func inRoom(_ place: LibraryPlace) -> [LibrarySearch.Hit] { place == .broll ? hits.filter { $0.clip.sections.contains(Self.broll) } : hits }

    /// The biggest sections, with how many of the clips that match the rest of the filter are in each.
    func sections(_ place: LibraryPlace, most: Int = 7) -> [(name: String, count: Int)] {
        var rest = filter
        rest.section = nil
        var counts: [String: Int] = [:]
        let clips = inRoom(place).map(\.clip).filter(rest.keeps)
        for clip in clips { for s in clip.sections { counts[s, default: 0] += 1 } }
        var out = counts.map { (name: $0.key, count: $0.value) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }
        if place == .broll { out.removeAll { $0.name == Self.broll } }
        if out.count > most {
            let on = out.dropFirst(most).first { $0.name == filter.section }
            out = Array(out.prefix(most)) + (on.map { [$0] } ?? [])
        }
        return out
    }

    func total(_ place: LibraryPlace) -> Int {
        var rest = filter
        rest.section = nil
        return inRoom(place).count { rest.keeps($0.clip) }
    }

    // MARK: Going around

    func show(_ place: LibraryPlace) {
        if place != shown {
            filter = LibraryFilter()
            closeAll()
            (picked, pickedFrom, inside, query) = ([], nil, nil, "")
            look()
        }
        let first = shown == nil
        shown = place
        if first { reload() }
    }

    func leave() {
        closeAll()
        (shown, card, question, showsDrives) = (nil, nil, nil, false)
        closeArchive()
    }

    private func closeAll() {
        (open, watching, photo) = (nil, nil, nil)
        player.close()
    }

    func openClip(_ id: String, at time: Double? = nil, play: Bool = true) {
        guard let clip = clip(id) else { return }
        if isOut(clip) {
            closeAll()
            return problem = "\(clip.drive ?? "Its drive") isn't connected. Plug it in to open \(clip.label)."
        }
        start = time
        open = id
        if let take = originalTake(clip), !take.more.isEmpty {
            player.load(take, at: time, play: play)
        } else {
            player.load(clip.plays, spare: clip.preview, length: clip.length, at: time, play: play)
        }
    }

    func closeClip() { closeAll() }

    func watch(_ video: FinishedVideo?) {
        closeAll()
        watching = video
        if let video { player.load(video.video, length: 0, play: true) }
    }

    func showPhoto(_ id: String?) { photo = id }

    private func stepPhoto(_ by: Int) {
        guard let i = photos.firstIndex(where: { $0.id == photo }), photos.indices.contains(i + by) else { return }
        photo = photos[i + by].id
    }

    /// The clip before or after the one that is open, as the grid shows them.
    func step(_ by: Int) {
        guard let open, let place = shown else { return }
        let all = rows(place)
        guard let i = all.firstIndex(where: { $0.clip.id == open }), all.indices.contains(i + by) else { return }
        openClip(all[i + by].clip.id, at: all[i + by].moment?.start)
    }

    func pick(_ id: String, range: Bool) {
        guard let shown else { return }
        let all = shown == .photos ? photos.map(\.id) : rows(shown).map(\.clip.id)
        (picked, pickedFrom) = TakeLibrary.pick(id, in: all, picked: picked, from: pickedFrom, range: range)
    }

    func pickNone() { (picked, pickedFrom) = ([], nil) }
    func pickAll(_ ids: [String]) {
        if shown == .photos { picked.formUnion(ids); return }
        picked = Set(ids)
        pickedFrom = nil
        trimSelection()
    }

    // A search can complete while a selection is being made. Restrict every bulk
    // action, including drag, export and Delete, to the clips still on screen.
    private var visiblePicks: Set<String> {
        guard !picked.isEmpty, let shown, shown == .all || shown == .broll else { return picked }
        return Set(inRoom(shown).compactMap { hit in
            let clip = hit.clip
            guard picked.contains(clip.id), filter.keeps(clip), shown != .all || matchesWorkflow(clip) else { return nil }
            return clip.id
        })
    }

    private func trimSelection() {
        let visible = visiblePicks
        if visible != picked { picked = visible }
        if let anchor = pickedFrom, !visible.contains(anchor) { pickedFrom = nil }
    }

    var pickedClips: [LibraryClip] {
        let ids = visiblePicks
        return ids.isEmpty ? [] : clips.filter { ids.contains($0.id) }
    }

    /// True when Esc closed something.
    func back() -> Bool {
        if question != nil { question = nil } else if card != nil { putOffTakes() } else if showsDrives { showsDrives = false } else if open != nil || watching != nil || photo != nil { closeAll() } else if !picked.isEmpty { pickNone() } else if !query.isEmpty { query = "" } else if inside != nil { closeArchive() } else { return false }
        return true
    }

    /// A key pressed while the Library is on screen, and not into text. Returns whether it did something.
    func key(_ code: UInt16, _ letter: String) -> Bool {
        if code == 53 { return back() }
        // The question is answered with the mouse, so a key can't delete.
        guard question == nil else { return false }
        if card != nil {
            switch letter {
            case "k": choose(true)
            case "d": choose(false)
            default: return false
            }
            return true
        }
        guard !showsDrives else { return false }
        switch code {
        case 49 where open != nil || watching != nil: player.toggle()
        case 123, 124:
            let by = code == 123 ? -1 : 1
            if photo != nil { stepPhoto(by) } else if open != nil { step(by) } else { return false }
        case 51:
            if let photo { askDelete(photos: photos.filter { $0.id == photo }) } else if shown == .photos { askDelete(photos: photos.filter { picked.contains($0.id) }) } else if let clip = clip(open) { askDelete([clip]) } else { askDelete(pickedClips) }
        default: return false
        }
        return true
    }

    // MARK: Changing words

    func tell(_ text: String) {
        guard !text.isEmpty else { return }
        toldCount += 1
        let mine = toldCount
        told = text
        Task {
            try? await Task.sleep(for: .seconds(5))
            if toldCount == mine { told = nil }
        }
    }

    /// Runs one change, then reads the list again, also after it failed: part of it may have been done.
    @discardableResult
    private func change(_ doing: String, again: Bool = true, _ work: (FootageRoom) async throws -> String) async -> Bool {
        guard busy == nil else { tell("Wait for the last change to finish"); return false }
        guard let footage else { problem = FootageTrouble.absent.localizedDescription; return false }
        busy = doing
        problem = nil
        var ok = true
        do { tell(try await work(footage)) } catch {
            ok = false
            problem = error.localizedDescription
        }
        busy = nil
        if again { reload() }
        return ok
    }

    @discardableResult
    func edit(_ ids: [String], _ change: ClipEdit) async -> Bool {
        let ids = ids.filter { clip($0)?.isMade != true }
        guard !ids.isEmpty, !change.isEmpty else { return true }
        let before = list
        // Shown at once. The list that is read after says what is true.
        for id in ids { apply(change, to: id) }
        let ok = await self.change("Saving") { try await $0.edit(ids, change); return "" }
        if !ok {
            list = before
            look()
        }
        return ok
    }

    private func apply(_ e: ClipEdit, to id: String) {
        func set(_ c: inout LibraryClip) {
            func word(_ new: String?, _ old: String?) -> String? { new.map { $0.isEmpty ? nil : $0 } ?? old }
            (c.title, c.summary, c.status, c.idea) = (word(e.title, c.title), word(e.summary, c.summary), word(e.status, c.status), word(e.idea, c.idea))
            c.tags = c.tags.filter { !e.removeTags.contains($0) } + e.addTags.filter { !c.tags.contains($0) }
            c.sections = c.sections.filter { !e.removeSections.contains($0) } + e.addSections.filter { !c.sections.contains($0) }
        }
        if let i = list.clips.firstIndex(where: { $0.id == id }) { set(&list.clips[i]) }
        if let i = list.elsewhere.firstIndex(where: { $0.id == id }) { set(&list.elsewhere[i]) }
        look()
    }

    @discardableResult
    func correct(_ id: String, line: Int, to text: String) async -> Bool {
        guard let lines = said[id], lines.indices.contains(line), lines[line].text != text, !text.isEmpty else { return true }
        return await change("Saving") { try await $0.correct(id, line: line, to: text); return "" }
    }

    /// Opens a clip with the cursor in its title.
    func openToEdit(_ id: String) {
        openClip(id, play: false)
        wantsTitle = true
    }

    /// Claude writes these clips' words again, one at a time. Other changes can go on meanwhile.
    func describe(_ ids: [String]) async {
        let new = ids.filter { !writing.contains($0) }
        guard !new.isEmpty else { return }
        guard let footage else { problem = FootageTrouble.absent.localizedDescription; return }
        writing += new
        problem = nil
        var done = 0
        for (i, id) in new.enumerated() {
            do {
                try await footage.describe(id)
                done += 1
                reload()
            } catch {
                let name = clip(id)?.label ?? "A clip", left = new.count - i - 1
                problem = "\(name) wasn't described again. \(error.localizedDescription)" + (left > 0 ? " \(left) more \(left == 1 ? "was" : "were") not tried." : "")
                break
            }
            writing.removeAll { $0 == id }
        }
        writing.removeAll { new.contains($0) }
        if done > 0 { tell(done == 1 ? "Described again" : "\(done) clips described again") }
    }

    // MARK: Moving and deleting. These only ask: the dialog's button does it.

    struct Spot: Identifiable, Equatable {
        var id: String { to }
        let to: String, name: String, mounted: Bool
    }

    /// Where clips can be filed.
    var spots: [Spot] {
        [Spot(to: "library", name: now.libraryName ?? "Library drive", mounted: now.libraryIn), Spot(to: "archive", name: now.archiveName ?? "Archive drive", mounted: now.archiveIn)]
            + now.cards.map { Spot(to: "card:" + $0, name: $0, mounted: true) }
    }

    nonisolated static func spot(_ c: LibraryClip) -> String { c.place == "card" ? "card:" + (c.drive ?? "") : c.place }

    nonisolated private static func clips(_ n: Int) -> String { "\(n) clip\(n == 1 ? "" : "s")" }

    private func question(_ title: String, _ clips: [LibraryClip], _ lines: [String], button: String, red: Bool = true, _ run: @escaping @MainActor (PersonConfirmed) async throws -> String) {
        question = LibraryQuestion(title: title, lines: lines, items: clips.map { "\($0.label) (\(clockText($0.length)), \(sizeText($0.size)))" },
                                   total: "\(Self.clips(clips.count)), \(sizeText(clips.reduce(0) { $0 + $1.size })) in all", button: button, red: red, run: run)
    }

    func askDelete(_ clips: [LibraryClip]) {
        guard !clips.isEmpty else { return }
        problem = nil
        if clips.contains(where: \.isMade) { return problem = "A clip made by AI belongs to its job, and goes to the Trash with it, in Jobs. Nothing was deleted." }
        if clips.contains(where: \.isTake) {
            guard clips.allSatisfy(\.isTake) else { return problem = "Select takes and other footage separately to delete them." }
            let found = clips.compactMap { clip -> TakeItem? in
                // Only the actual original can be matched safely. A filed copy has another path.
                guard var take = originalTake(clip) else { return nil }
                // Say the name shown on the card in the Trash question, even if Footage named it.
                take.title = clip.label
                return take
            }
            guard found.count == clips.count, let askTrashTakes else { return problem = "Open the original take in the Cutting room to delete it and its copies." }
            askTrashTakes(found)
            return
        }
        if clips.contains(where: { $0.place == "inbox" }) { return problem = "A clip that is still waiting to be filed can't be deleted yet. Nothing was deleted." }
        let out = Set(clips.filter { $0.file == nil }.map { $0.drive ?? "its drive" }).sorted()
        if !out.isEmpty { return problem = "\(out.joined(separator: " and ")) \(out.count == 1 ? "is" : "are") not plugged in. Plug it in to delete these clips. Nothing was deleted." }
        let ids = clips.map(\.id)
        question("Delete from everywhere?", clips, [
            "Each clip is removed from wherever it is: its drive, a copy on a card that is plugged in, and a copy waiting on this Mac.",
            "Everything goes to the macOS Trash, with its sound, preview and notes, so you can put it back until you empty the Trash. It won't be imported again.",
        ], button: "Move to Trash") { [weak self] yes in
            guard let self else { return "" }
            let done = try await self.need().delete(ids, yes)
            return Self.summed(done, "Moved", "to the Trash")
        }
    }

    func askMove(_ clips: [LibraryClip], to: String) {
        problem = nil
        let moving = clips.filter { $0.place != "mac" && !$0.isMade && Self.spot($0) != to }
        guard !moving.isEmpty, let dest = spots.first(where: { $0.to == to }) else { return problem = "There is nothing to move there." }
        let takes = moving.count(where: \.isTake)
        if takes > 0, to.hasPrefix("card:") { return problem = "A take is filed on the library or archive drive, not on a card." }
        if moving.contains(where: { $0.place == "inbox" }) { return problem = "A clip that is still waiting to be filed can't be moved yet. Nothing was moved." }
        var out = Set(moving.filter { !$0.isTake && $0.file == nil }.map { $0.drive ?? "its drive" })
        if !dest.mounted { out.insert(dest.name) }
        if !out.isEmpty { return problem = "\(out.sorted().joined(separator: " and ")) \(out.count == 1 ? "is" : "are") not plugged in. Nothing was moved." }
        let ids = moving.map(\.id)
        let after = takes == moving.count ? "The take stays where it is." : "Only then does the old copy go to the Trash." + (takes > 0 ? " Takes stay where they are." : "")
        question("Move to \(dest.name)?", moving, [
            "Each clip is copied to \(dest.name) with its sound, read back and checked. \(after) Big clips take a while.",
        ] + (to.hasPrefix("card:") ? ["A clip you move onto a card stays there: the card is never cleared of it."] : []), button: "Move \(Self.clips(moving.count))", red: false) { [weak self] yes in
            guard let self else { return "" }
            let done = try await self.need().move(ids, to: to, yes)
            return Self.summed(done, "Moved", "to \(dest.name)")
        }
    }

    func askDelete(photos: [LibraryPhoto]) {
        guard !photos.isEmpty else { return }
        problem = nil
        let ids = photos.map(\.id), n = photos.count
        question = LibraryQuestion(title: "Delete \(n) photo\(n == 1 ? "" : "s")?", lines: [
            "Each photo is removed from everywhere: this Mac, the library drive, and the card if it is plugged in.",
            "Everything goes to the Trash, so it can come back until the Trash is emptied. They won't be imported again.",
        ], items: photos.map(\.name), total: "\(n) photo\(n == 1 ? "" : "s") in all", button: "Move to Trash") { [weak self] yes in
            guard let self else { return "" }
            let done = try await self.need().delete(photos: ids, yes)
            return Self.summed(done, "Moved", "to the Trash", what: "photo")
        }
    }

    private func need() throws -> FootageRoom {
        guard let footage else { throw FootageTrouble.absent }
        return footage
    }

    /// Says what did not work, if anything. Part of it may have.
    nonisolated static func summed(_ done: [ClipResult], _ verb: String, _ to: String, what: String = "clip") -> String {
        let bad = done.filter { !$0.ok }, good = done.count - bad.count
        let moved = "\(verb) \(good) \(what)\(good == 1 ? "" : "s") \(to)."
        guard !bad.isEmpty else { return good == 0 ? "Nothing to do." : moved }
        return moved + " \(bad.count) stayed where \(bad.count == 1 ? "it was" : "they were"): " + bad.map { $0.name + ($0.error.map { ", \($0)" } ?? "") }.joined(separator: "; ") + "."
    }

    /// The dialog's button.
    func answer(_ asked: LibraryQuestion, _ yes: PersonConfirmed) {
        question = nil
        Task {
            await change("Working", again: true) { _ in
                let said = try await asked.run(yes)
                if said.contains(" stayed where ") { throw FootageTrouble.said(said) }
                return said
            }
            pickNone()
        }
    }

    // MARK: Export selected footage

    func askExport() {
        let selected = pickedClips
        guard !selected.isEmpty, busy == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = "Export"
        panel.message = "Choose a folder for the original videos."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task { await exportClips(selected, to: folder) }
    }

    /// Copies the original videos without changing the library or exporting a small preview.
    func exportClips(_ selected: [LibraryClip], to folder: URL) async {
        guard !selected.isEmpty, busy == nil else { return }
        busy = "Exporting footage"
        problem = nil
        defer { busy = nil }
        var saved: [URL] = [], failed: [String] = []
        for selectedClip in selected {
            do {
                let original = await source(selectedClip.id, original: true)
                let file: URL
                switch original {
                case .file(let url, small: false): file = url
                case .missing(let reason): throw FootageTrouble.said(reason)
                case .file: throw FootageTrouble.said("The original video isn't available.")
                }
                var files = [file]
                if let clip = clip(selectedClip.id), let take = originalTake(clip) {
                    for part in take.more {
                        guard let url = EditMedia.find(part.file, near: take.movie) else {
                            throw FootageTrouble.said("A continuation of this take couldn't be found.")
                        }
                        files.append(url)
                    }
                }
                let title = selectedClip.title, originals = files
                let exported = try await Task.detached(priority: .utility) {
                    try Self.copyFootage(originals, title: title, to: folder)
                }.value
                saved.append(exported)
            } catch {
                failed.append("\(selectedClip.label): \(error.localizedDescription)")
            }
        }
        if !saved.isEmpty {
            tell("Exported \(saved.count) clip\(saved.count == 1 ? "" : "s") to \(folder.lastPathComponent).")
        }
        if !failed.isEmpty {
            problem = "Couldn't export \(failed.count) clip\(failed.count == 1 ? "" : "s"). " + failed.joined(separator: "\n")
        }
    }

    /// A clip with continuations is one folder of the original parts, in recording order.
    /// Stage the copy in its destination so a failed copy never leaves an incomplete export there.
    nonisolated private static func copyFootage(_ files: [URL], title: String?, to folder: URL) throws -> URL {
        let fm = FileManager.default
        guard let first = files.first else { throw CocoaError(.fileNoSuchFile) }
        let stem = first.deletingPathExtension().lastPathComponent
        let name = stem + ExportName.suffix(title, take: stem)
        let work = folder.appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: work) }

        let multiple = files.count > 1
        let staged = multiple ? work : work.appendingPathComponent(first.lastPathComponent)
        for (index, source) in files.enumerated() {
            let original = source.resolvingSymlinksInPath()
            guard try original.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw CocoaError(.fileReadUnknown)
            }
            let target = multiple ? work.appendingPathComponent(String(format: "%02d - ", index + 1) + source.lastPathComponent) : staged
            try fm.copyItem(at: original, to: target)
        }

        var number = 1
        while true {
            let version = number == 1 ? name : "\(name) \(number)"
            let target = folder.appendingPathComponent(version, isDirectory: multiple)
            let destination = multiple ? target : target.appendingPathExtension(first.pathExtension)
            if fm.fileExists(atPath: destination.path) {
                number += 1
                continue
            }
            do {
                try fm.moveItem(at: staged, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                number += 1
            }
        }
    }

    // MARK: Photos

    func savePhotos(_ photos: [LibraryPhoto]) async {
        guard !photos.isEmpty else { return }
        let day = photos.compactMap(\.filmed).min().map { $0.formatted(.iso8601.year().month().day()) }
        await change("Saving to Downloads", again: false) {
            let folder = try await $0.save(photos: photos.map(\.id), folder: "Photos" + (day.map { " " + $0 } ?? ""))
            if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            return "Saved \(photos.count) photo\(photos.count == 1 ? "" : "s") to Downloads."
        }
        pickNone()
    }

    // MARK: A card

    /// Takes on a plugged-in card that wait for a choice.
    func choosable(_ name: String) -> [LibraryDrive.Take] {
        drives.first { $0.role == .card && $0.name == name && $0.mounted }?.takes.filter { [.new, .queued, .waiting].contains($0.status) } ?? []
    }

    /// Opens the takes of a card that was just plugged in, when Footage is set to ask. Once: "Not now" holds.
    private func offerTakes() {
        guard now.asks, card == nil, shown != nil else { return }
        for name in arrived {
            let new = Set(drives.first { $0.name == name && $0.role == .card && $0.mounted }?.fresh.map(\.key) ?? [])
            if !new.isEmpty, putOff[name] != new { return openCard(name) }
        }
    }

    func openCard(_ name: String) {
        showsDrives = false
        closeAll()
        card = name
        choices = [:]
        choosing = choosable(name).first?.key
        guard let footage else { return }
        // Makes the pictures that are missing, which reads the card.
        Task { if let d = try? await footage.drives(pictures: true), card == name { take(d) } }
    }

    /// Keeps or deletes the take that is marked, and goes on to the next one without a choice.
    private func choose(_ keep: Bool) {
        guard let card, let now = choosing else { return }
        choices[now] = keep
        let all = choosable(card).map(\.key)
        guard let i = all.firstIndex(of: now) else { return }
        choosing = (all[(i + 1)...] + all[...i]).first { choices[$0] == nil } ?? now
    }

    func putOffTakes() {
        if let card { putOff[card] = Set(drives.first { $0.name == card && $0.role == .card }?.fresh.map(\.key) ?? []) }
        card = nil
    }

    func keepTakes(_ keys: [String]) async {
        guard !keys.isEmpty else { return }
        if await change("Starting the import", { try await $0.keep(takes: keys); return "Importing \(keys.count)." }) { card = nil }
    }

    /// Nothing is imported until the question is answered when something is to be deleted.
    func decide(_ takes: [LibraryDrive.Take], delete: Set<String>) {
        let drop = takes.filter { delete.contains($0.key) }, keep = takes.filter { !delete.contains($0.key) }.map(\.key)
        guard !drop.isEmpty else { Task { await keepTakes(keep) }; return }
        let only = drop.count { $0.status != .waiting }, here = drop.count - only
        question = LibraryQuestion(title: "Delete \(drop.count) take\(drop.count == 1 ? "" : "s")?", lines: [
            only == 0 ? "" : only == 1 ? "One was never copied, so the card has the only copy." : "\(only) were never copied, so the card has the only copy.",
            here == 0 ? "" : here == 1 ? "One is also on this Mac. That copy goes too." : "\(here) are also on this Mac. Those copies go too.",
            "Everything goes to the Trash, so you can put it back until you empty it. The card gets its space back once the Trash is emptied.",
            keep.isEmpty ? "" : "The \(keep.count == 1 ? "one" : "\(keep.count)") you keep \(keep.count == 1 ? "starts" : "start") importing right after.",
        ].filter { !$0.isEmpty }, items: drop.map { "\($0.title ?? $0.name) (\(clockText($0.length)), \(sizeText($0.size)))" },
        total: "\(drop.count) take\(drop.count == 1 ? "" : "s"), \(sizeText(drop.reduce(0) { $0 + $1.size })) in all", button: "Move to Trash") { [weak self] yes in
            guard let self else { return "" }
            let failed = try await self.need().decide(keep: keep, delete: drop.map(\.key), yes)
            self.card = nil
            guard failed.isEmpty else { throw FootageTrouble.said("Could not fully delete " + failed.map { $0.name + ($0.error.map { " (\($0))" } ?? "") }.joined(separator: ", ") + ".") }
            return "Moved \(drop.count) take\(drop.count == 1 ? "" : "s") to the Trash." + (keep.isEmpty ? "" : " Importing \(keep.count).")
        }
    }

    // MARK: Something was plugged in

    /// The link Footage opens: `freethecam://library?plugged=NAME`. nil: not for the Library.
    nonisolated static func plugged(_ url: URL) -> [String]? {
        guard url.scheme == "freethecam", url.host == "library", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // A space comes as a plus sign, which URLComponents leaves alone.
        let query = (parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%20")
        var plain = URLComponents()
        plain.percentEncodedQuery = query
        return (plain.queryItems ?? []).filter { $0.name == "plugged" }.compactMap(\.value).map { String($0.filter { !$0.isNewline }.prefix(80)) }.filter { !$0.isEmpty }
    }

    /// While a take is recorded nothing on screen changes: it is kept for after. Returns whether to show it now.
    func arrive(_ names: [String], recording: Bool) -> Bool {
        if recording {
            waiting += names.filter { !waiting.contains($0) }
            return false
        }
        for name in names {
            arrived.removeAll { $0 == name }
            arrived.append(name)
            arrivedNew[name] = nil
        }
        waiting = []
        reload()
        return true
    }

    func forgetArrival() { (arrived, arrivedNew) = ([], [:]) }

    /// Which card, how many new clips, and what is happening to them. nil: nothing was plugged in.
    var arrivalLine: String? {
        guard !arrived.isEmpty else { return nil }
        var line = arrived.map { name in
            guard let n = arrivedNew[name] else { return "\(name) is plugged in." }
            return n == 0 ? "\(name): nothing new." : "\(name): \(n) new clip\(n == 1 ? "" : "s")."
        }.joined(separator: " ")
        if now.importing {
            line += " " + (now.last ?? "Importing.")
        } else if now.asks, drives.contains(where: { arrived.contains($0.name) && !$0.fresh.isEmpty }) {
            line += " Choose what to keep."
        } else if arrivedNew.values.contains(where: { $0 > 0 }), let last = now.last {
            line += " " + last
        }
        return line
    }

    // MARK: The drive

    struct DriveLine: Equatable { let name: String, text: String, isIn: Bool }

    /// The library drive, and what is missing without it.
    var driveLine: DriveLine? {
        guard state == .ready, let name = now.libraryName else { return nil }
        if now.libraryIn { return .init(name: name, text: "Plugged in.", isIn: true) }
        let text = clips.contains { $0.drive == name && isOut($0) } ? "Not plugged in. Plug it in to see its clips." : "Not plugged in."
        return .init(name: name, text: text, isIn: false)
    }
}
