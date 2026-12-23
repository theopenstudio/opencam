import AVFoundation
import AppKit
import Call
import Capture
import Document
import Foundation

/// A call with guests who came in by a link, in the Studio. The host page runs the call (`CallPage`). This keeps what each
/// guest's own recorder sends, piece by piece, lines it up with the take by the Mac's clock, and puts it in the take.
/// See Web/README.md for the call itself, and `GuestStore` for what is kept on disk.
@MainActor
final class CallModel: ObservableObject {
    enum Phase: Equatable {
        case off
        case on
        /// End Call was pressed: guests are told, and what they still have keeps coming.
        case ending
    }

    @Published private(set) var phase = Phase.off
    @Published private(set) var state = CallState(room: .idle)
    /// What each guest still has to send, in bytes.
    @Published private(set) var left: [String: Int] = [:]
    /// What each guest sent in this call that is on this Mac, in bytes.
    @Published private(set) var here: [String: Int] = [:]
    /// The pieces counted in `here`: one that is sent again counts once.
    private var counted: Set<String> = []
    /// The guest whose card shows the call: the first one who came.
    @Published private(set) var shown: String?
    private(set) var page: CallPage?
    private(set) var room: String?
    /// Each guest's picture, as their recorder said.
    private var sizes: [String: CGSize] = [:]
    /// The link waiting for its guest. Copy Guest Link gives the same one until somebody joins with it.
    private var waiting: (guest: String, link: String)?
    private var names: [String: String] = [:]
    /// The host page's clock minus the Mac's, in milliseconds.
    private var pageOffset: Double?
    private var measuring: Task<Double?, Never>?
    /// Host page time = a guest's time + this, in milliseconds.
    private var guestClocks: [String: Double] = [:]

    private struct Recorded {
        let movie: URL
        var parts: [PartClock] = []
        var guests: Set<String> = []
        var finished = false
        var thrown = false
    }
    /// The takes recorded in this call, by name.
    private var takes: [String: Recorded] = [:]
    /// The part being recorded now.
    private var now: (take: String, part: Int)?
    private var stores: [URL: GuestStore] = [:]
    private var bringing: Set<GuestStore.SegmentID> = []
    /// Changes to guests' records, one after another.
    private var queue: Task<Void, Never>?

    /// OpenCam's camera and mic for the call, and the name guests see. Asked when the page is ready.
    var devices: () -> (camera: FromApp.Camera?, mic: FromApp.Mic?, name: String) = { (nil, nil, "") }
    var onProblem: (String) -> Void = { _ in }
    var onShow: (String) -> Void = { _ in }
    /// A guest's own recording, ready for its take: the movie, the guest, their name, the stretches. true: it is in.
    var onShots: (URL, String, String, [Timeline.Picture]) -> Bool = { _, _, _, _ in false }
    /// A call was opened. A take that is already recording joins it.
    var onStarted: () -> Void = {}
    /// The card that shows the call came or went.
    var onShown: (String?) -> Void = { _ in }
    /// The picture has to be laid out again.
    var onLayout: () -> Void = {}

    var isOn: Bool { phase != .off }

    /// Settings, Calls.
    static var place: CallPlace {
        let d = UserDefaults.standard
        func read(_ key: String) -> String { (d.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return CallPlace(server: read("call.server"), key: read("call.key"), site: read("call.site"))
    }

    /// What is missing before a guest can be invited. nil: nothing.
    static var missing: String? {
        let place = place
        if place.server.isEmpty || place.key.isEmpty || !CallSecret.there || place.site.isEmpty {
            return "Set up calls first: in Settings, Calls, paste your LiveKit address, key and secret, and your guest page's address."
        }
        return place.problem
    }

    /// The guest's card size in the picture. nil: it isn't there.
    func size(of guest: String) -> CGSize? {
        guard page != nil, guest == shown else { return nil }
        return sizes[guest] ?? CGSize(width: 16, height: 9)
    }

    func name(of guest: String) -> String {
        let name = names[guest]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Your guest" : name
    }

    // MARK: Starting and ending

    /// Opens a new call and copies a guest link.
    func start() {
        guard phase == .off else { return copyLink() }
        if let missing = Self.missing { return onProblem(missing) }
        guard let page = CallPage() else { return onProblem("This copy of OpenCam has no call page. Build it with Web/build.mjs --app.") }
        open(page)
        copyLink()
    }

    /// The call is on, in this page.
    func open(_ page: CallPage) {
        page.onMessage = { [weak self] in self?.got($0) }
        self.page = page
        room = CallNames.newRoom()
        here = [:]
        counted = []
        phase = .on
        state = CallState(room: .connecting)
        onLayout()
        onStarted()
    }

    /// The link for the next guest, on the clipboard.
    func copyLink() {
        guard phase == .on, let room else { return }
        if waiting == nil {
            guard let secret = CallSecret.read() else { return onProblem("The call's secret isn't in your keychain. Paste it again in Settings, Calls.") }
            let guest = CallNames.newGuest()
            let expires = UInt32(min(Date().addingTimeInterval(Double(CallToken.guestDays) * 86_400).timeIntervalSince1970, Double(UInt32.max)))
            do {
                let code = try InviteCode(room: room, guest: guest, expires: expires, host: devices().name).code(secret: secret)
                waiting = (guest, CallLink.short(site: Self.place.site, code: code))
            } catch {
                return onProblem("Could not make a guest link: \(error.localizedDescription)")
            }
        }
        guard let link = waiting?.link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        onShow("Guest link copied")
    }

    /// Ends the call for everyone. What guests still have keeps coming, and the call closes once they are done.
    func end() {
        guard phase == .on else { return }
        page?.send(.end)
        phase = .ending
        waiting = nil
        doneSending()
    }

    /// Leaves now. What came is kept, and what can be played goes into its take.
    func leave() {
        guard phase != .off else { return }
        page?.send(.leave)
        // A moment to say goodbye, then the camera and mic are let go.
        let closing = page
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            closing?.close()
        }
        page = nil
        phase = .off
        state = CallState(room: .idle)
        room = nil
        waiting = nil
        left = [:]
        measuring?.cancel()
        measuring = nil
        pageOffset = nil
        shown = nil
        onShown(nil)
        onLayout()
        let all = Array(takes.keys)
        later { [weak self] in for take in all { await self?.bringAll(take, anyway: true) } }
    }

    private func doneSending() {
        if phase == .ending, state.guests.isEmpty || state.room == .disconnected { leave() }
    }

    // MARK: The take

    /// A new take started with the call on, or the call was opened in the middle of one. A second call in the same take
    /// goes on with its parts, so what the first one recorded keeps its place.
    func takeStarted(_ take: String, movie: URL) {
        guard phase == .on, CallNames.isTake(take), takes[take] == nil else { return }
        takes[take] = Recorded(movie: movie)
    }

    /// The call was opened while this take was being made. `time`: where the take is, when it is recording now. nil: it is paused,
    /// and guests start with Resume.
    func join(_ take: String, movie: URL, recordingAt time: Double?) {
        takeStarted(take, movie: movie)
        if let time { partStarted(take, at: time) }
    }

    /// The take's parts, as guests were told to record them.
    func parts(of take: String) -> [PartClock] { takes[take]?.parts ?? [] }

    /// Record or Resume: guests record a new part.
    func partStarted(_ take: String, at time: Double) {
        guard page != nil, var t = takes[take], !t.finished, now == nil else { return }
        let part = t.parts.count
        t.parts.append(PartClock(part: part, start: time))
        takes[take] = t
        now = (take, part)
        page?.send(.record(take: take, part: part))
        measureClock()
    }

    /// Pause or Stop.
    func partEnded(at time: Double) {
        guard let now else { return }
        self.now = nil
        page?.send(.stop(take: now.take, part: now.part))
        guard var t = takes[now.take], let i = t.parts.lastIndex(where: { $0.part == now.part }) else { return }
        if time > t.parts[i].start { t.parts[i].end = time }
        takes[now.take] = t
        keepParts(now.take)
    }

    /// While a part records, until its clock is read.
    func tick(_ pair: (host: Double, file: Double)?) {
        guard let now, let pair, var t = takes[now.take], let i = t.parts.lastIndex(where: { $0.part == now.part }), t.parts[i].clock == nil else { return }
        t.parts[i].clock = pair.host - pair.file
        takes[now.take] = t
        keepParts(now.take)
    }

    /// The take is saved. If it was thrown away, nothing of the guests goes in, and what they sent stays in the guests folder.
    func takeFinished(_ take: String, length: Double, thrown: Bool) {
        if now?.take == take { partEnded(at: length) }
        guard var t = takes[take] else { return }
        if let i = t.parts.indices.last, t.parts[i].end == nil || t.parts[i].end! <= t.parts[i].start { t.parts[i].end = length }
        t.finished = true
        t.thrown = thrown
        takes[take] = t
        keepParts(take)
        guard !thrown else { return }
        // With the call already left, nothing more is coming: what came is used.
        let anyway = phase == .off
        later { [weak self] in await self?.bringAll(take, anyway: anyway) }
    }

    // MARK: What the page says

    private func got(_ message: ToApp) {
        switch message {
        case .ready:
            connect()
        case let .state(new):
            state = new
            for g in new.guests where !g.name.isEmpty { names[g.id] = g.name }
            if let w = waiting, new.guests.contains(where: { $0.id == w.guest }) { waiting = nil }
            if shown == nil, let first = new.guests.first {
                shown = first.id
                onShown(first.id)
            }
            left = left.filter { $0.value > 0 }
            onLayout()
            doneSending()
        case let .clock(guest, offset, _):
            guestClocks[guest] = offset
        case let .guestRecording(s):
            started(s)
        case .guestStopped:
            break
        case let .piece(p):
            keep(p)
        case let .upload(guest, _, bytes, _):
            left[guest] = bytes > 0 ? bytes : nil
            doneSending()
        case let .error(code, text, guest):
            let who = guest.map { name(of: $0) + ": " } ?? ""
            onProblem(code == "connect" ? "Could not join the call: \(text) Check the address, key and secret in Settings, Calls." : "The call: \(who)\(text)")
        case let .log(text):
            NSLog("OpenCam call: %@", text)
        }
    }

    private func connect() {
        guard let page, let room else { return }
        guard let secret = CallSecret.read() else { return onProblem("The call's secret isn't in your keychain. Paste it again in Settings, Calls.") }
        let place = Self.place, d = devices()
        let token = CallToken.host(key: place.key, secret: secret, room: room, name: d.name)
        page.send(.connect(server: place.server, token: token, camera: d.camera, mic: d.mic, fit: .cover, name: d.name))
        measureClock()
        // The page loaded again in the middle of a part.
        if let now { page.send(.record(take: now.take, part: now.part)) }
    }

    private func measureClock() {
        guard let page else { return }
        let before = measuring
        measuring = Task { [weak self] () -> Double? in
            _ = await before?.value
            let offset = await page.clockOffset()
            if let offset { self?.pageOffset = offset }
            return offset ?? self?.pageOffset
        }
    }

    /// The page's clock, as read last.
    private func offset() async -> Double? {
        if let measuring, let read = await measuring.value { return read }
        return pageOffset
    }

    /// A guest's recorder started a segment.
    private func started(_ s: SegmentStart) {
        guard var t = takes[s.take] else { return }
        t.guests.insert(s.guest)
        takes[s.take] = t
        if s.width > 0, s.height > 0, sizes[s.guest] != CGSize(width: s.width, height: s.height) {
            sizes[s.guest] = CGSize(width: s.width, height: s.height)
            onLayout()
        }
        let store = storage(for: t.movie), name = names[s.guest] ?? "", room = room ?? ""
        later { [weak self] in
            guard let self else { return }
            let offset = await self.offset(), parts = self.takes[s.take]?.parts ?? [], movie = self.takes[s.take]?.movie.lastPathComponent
            do {
                try await store.change(take: s.take, guest: s.guest, name: name, room: room) { r in
                    if !name.isEmpty { r.name = name }
                    r.movie = movie
                    r.parts = parts
                    r.segment(s.part, s.segment) { g in
                        g.at = offset.map { (s.at - $0) / 1000 }
                        g.error = s.error / 1000
                        g.mime = s.mime
                        g.width = s.width
                        g.height = s.height
                    }
                }
            } catch {
                self.onProblem("Could not keep what your guest's recorder said: \(error.localizedDescription)")
            }
        }
    }

    /// A piece of a guest's recording. Saved, then answered, so the guest lets it go only once it's on this Mac.
    private func keep(_ p: Piece) {
        // Not from a take of this call: the guest keeps it.
        guard var t = takes[p.take] else { return }
        if p.kind == .full, !t.guests.contains(p.guest) {
            t.guests.insert(p.guest)
            takes[p.take] = t
        }
        let movie = t.movie, store = storage(for: movie), id = GuestStore.SegmentID(kind: p.kind, take: p.take, guest: p.guest, part: p.part, segment: p.segment)
        let started = p.kind == .full && p.seq == 0 ? guestClocks[p.guest].map { p.at + $0 } : nil
        Task { [weak self] in
            do {
                try await store.save(p)
                guard let self else { return }
                if p.kind == .full, self.counted.insert(p.guest + "/" + p.key).inserted { self.here[p.guest, default: 0] += p.data.count }
                if p.kind == .full { self.page?.send(.ack(guest: p.guest, key: p.key)) }
                if let started { self.noteStart(id, hostPage: started, of: movie) }
                if p.final { self.ended(id) }
            } catch {
                self?.onProblem("Your guest's recording could not be saved: \(error.localizedDescription)")
            }
        }
    }

    /// When the start of a segment wasn't heard, its first piece says it, on the guest's clock.
    private func noteStart(_ id: GuestStore.SegmentID, hostPage at: Double, of movie: URL) {
        let store = storage(for: movie)
        later { [weak self] in
            guard let self, let offset = await self.offset() else { return }
            let parts = self.takes[id.take]?.parts ?? []
            _ = try? await store.change(take: id.take, guest: id.guest) { r in
                if r.parts.isEmpty { r.parts = parts }
                r.segment(id.part, id.segment) { g in if g.at == nil { g.at = (at - offset) / 1000 } }
            }
        }
    }

    /// The last piece of a segment came.
    private func ended(_ id: GuestStore.SegmentID) {
        guard let t = takes[id.take] else { return }
        let store = storage(for: t.movie)
        if id.kind == .backup {
            // The call quality copy: joined and kept beside the guest's own, as a spare.
            later { [weak self] in
                do {
                    guard let joined = try await store.join(id) else { return }
                    try await store.change(take: id.take, guest: id.guest) { r in r.segment(id.part, id.segment) { $0.backup = joined.lastPathComponent } }
                } catch {
                    self?.onProblem("The call's copy of your guest could not be joined: \(error.localizedDescription)")
                }
            }
            return
        }
        guard t.finished, !t.thrown else { return }
        later { [weak self] in await self?.bring(id, t.movie, anyway: false) }
    }

    // MARK: Into the take

    private func bringAll(_ take: String, anyway: Bool) async {
        guard let t = takes[take], t.finished, !t.thrown else { return }
        let store = storage(for: t.movie)
        for guest in t.guests.sorted() {
            for id in await store.segments(take: take, guest: guest, kind: .full) { await bring(id, t.movie, anyway: anyway) }
        }
    }

    /// A whole segment becomes a movie in the project, lined up and put in the take. Once.
    private func bring(_ id: GuestStore.SegmentID, _ movie: URL, anyway: Bool) async {
        guard !bringing.contains(id) else { return }
        bringing.insert(id)
        defer { bringing.remove(id) }
        let store = storage(for: movie), who = name(of: id.guest)
        guard let record = await store.record(take: id.take, guest: id.guest),
              record.segments.first(where: { $0.part == id.part && $0.segment == id.segment })?.added == nil else { return }
        do {
            guard let joined = try await store.join(id, anyway: anyway) else { return }
            let folder = movie.deletingLastPathComponent(), take = id.take
            // Copied in as a take of its own, part of this one, as Add Guest does: a .mov and its sound.
            let made = try await Task.detached(priority: .utility) { try await Importer.bring(joined, into: folder, partOf: take) }.value
            let length = try await AVURLAsset(url: made).load(.duration).seconds
            try await store.change(take: id.take, guest: id.guest) { r in
                r.segment(id.part, id.segment) { $0.file = joined.lastPathComponent; $0.length = length; $0.added = made.lastPathComponent }
            }
            let same = record.segments.filter { $0.part == id.part }.compactMap { s -> (part: Int, segment: Int, at: Double, length: Double)? in
                guard let at = s.at else { return nil }
                return (s.part, s.segment, at, s.segment == id.segment ? length : max(s.length ?? 1, 1))
            }
            // The take's parts as known here, which are newer than what was written down, if this call recorded it.
            let parts = takes[id.take]?.parts.isEmpty == false ? takes[id.take]?.parts ?? [] : record.parts
            guard let place = GuestLineUp.places(parts, same).first(where: { $0.segment == id.segment }) else {
                return onProblem("\(who)'s own recording is in the project as \(made.lastPathComponent), but OpenCam couldn't tell where it goes. Open the take, click Guest and Add Guest, and pick it.")
            }
            let shot = Timeline.Picture(file: made.lastPathComponent, offset: place.offset, length: length, from: record.name.isEmpty ? who : record.name,
                                        start: place.start, end: place.end)
            if onShots(movie, id.guest, record.name.isEmpty ? who : record.name, [shot]) { onShow("\(who)'s own recording is in the take") }
        } catch {
            onProblem("\(who)'s own recording could not go into the take: \(error.localizedDescription) What came is kept in the project's guests folder.")
        }
    }

    private func keepParts(_ take: String) {
        guard let t = takes[take] else { return }
        let store = storage(for: t.movie), guests = t.guests
        later { [weak self] in
            guard let parts = self?.takes[take]?.parts else { return }
            for guest in guests { _ = try? await store.change(take: take, guest: guest) { $0.parts = parts } }
        }
    }

    private func storage(for movie: URL) -> GuestStore {
        let root = GuestStore.root(for: movie)
        if let s = stores[root] { return s }
        let s = GuestStore(root: root)
        stores[root] = s
        return s
    }

    private func later(_ work: @escaping @MainActor () async -> Void) {
        let before = queue
        queue = Task { @MainActor in
            await before?.value
            await work()
        }
    }
}
