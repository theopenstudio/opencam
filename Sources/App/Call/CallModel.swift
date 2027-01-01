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
    /// The first guest with a card in the picture.
    @Published private(set) var shown: String?
    /// The guests with a card in the picture, in the order they came. People can come at any time, also in the middle of a take.
    @Published private(set) var cards: [String] = []
    /// Five visitors plus the host. Reserve a seat while a door pass is in flight.
    static let mostCards = 5
    func hasSeat(for id: String) -> Bool {
        var seats = Set(guests.map(\.id))
        seats.formUnion(expected.filter { $0.value.until > Date() }.keys)
        seats.formUnion(state.waiting.map(\.id).filter { letIn[$0] != nil })
        return seats.contains(id) || seats.count < Self.mostCards
    }
    @Published private(set) var screenPreviews: [String: NSImage] = [:]
    private(set) var screenPreviewOrder: [String] = [] {
        didSet {
            hiddenScreens.formIntersection(screenPreviewOrder)
            if let selectedScreen, selectedScreen != Self.ownScreen, !screenPreviewOrder.contains(selectedScreen) {
                self.selectedScreen = nil
            }
        }
    }
    static let ownScreen = "local-screen"
    @Published private(set) var selectedScreen: String?
    @Published private(set) var hiddenScreens = Set<String>()
    var focusedScreen: String? {
        if let selectedScreen, selectedScreen == Self.ownScreen ? sharing : screenPreviews[selectedScreen] != nil {
            return selectedScreen
        }
        return screenPreviewOrder.first { !hiddenScreens.contains($0) } ?? (sharing ? Self.ownScreen : nil)
    }
    func focusScreen(_ id: String?) {
        if let id { hiddenScreens.remove(id) }
        selectedScreen = id
    }
    func hideGuestScreen(_ id: String) {
        guard screenPreviews[id] != nil else { return }
        hiddenScreens.insert(id)
        if selectedScreen == id { selectedScreen = nil }
    }
    /// Everybody who was in the call, in the order they came.
    private var came: [String] = []
    /// What the page was told last about where to draw them. Told again when it loads again.
    private var placed: (places: [String: CGRect]?, round: Bool) = (nil, false)
    private(set) var page: CallPage?
    private(set) var room: String?
    /// Each guest's picture, as their recorder said.
    private var sizes: [String: CGSize] = [:]
    /// Guests who were taken out of this call. Their link still opens, so they stay out by name.
    @Published private(set) var removed: Set<String> = []
    /// Everybody you let in, and which visit of theirs: a click is for that one time they came, never for whoever comes later under the same name.
    /// The call server's name for a visit stays the same through a short drop, and is a new one for a reload, another tab or device, or a longer drop.
    /// Nobody else is ever in `state.guests`: a page can keep the pass it had once, and come back with it past the door.
    /// Whoever was taken out stays in here while they are there, as what they recorded still comes.
    private(set) var letIn: [String: String] = [:]
    /// Everybody who was let in at some time in this call. The copy this Mac makes of a guest can end a moment after they left.
    private var wereIn: Set<String> = []
    /// Let in at the door of the room's link, and not in the call yet. The first visit of theirs that isn't one of `not` is the one you let in.
    private struct Expected { var name: String, until: Date, not: Set<String>, door: String }
    private var expected: [String: Expected] = [:]
    var passLasts = CallToken.letInLasts
    /// Who you let in by the room's link came into the call: the guest, and which visit at the door that was.
    var onCame: (String, String) -> Void = { _, _ in }
    /// What you saw when you let them in. They stay that in the call, the log and their files.
    private var labels: [String: String] = [:]
    /// Which visits the page says are there now, let in or not.
    private var present: [String: Set<String>] = [:]
    /// Whose small picture the page was asked to draw.
    private var drawn: Set<String> = []
    /// Pieces of each guest that are in memory until they are on the disk, and the most of them.
    private var saving: [String: (pieces: Int, bytes: Int64)] = [:]
    var savingMost: (pieces: Int, bytes: Int64) = (64, 512_000_000)
    /// In the call without you having let them in, and told to go.
    private var strangers: Set<String> = []
    /// The visits the call server was asked to hold back.
    private var heldBack: Set<String> = []
    private var insisting: Task<Void, Never>?
    /// The server is asked again to let a stranger go when they are still there after this long.
    var insistAfter = 5.0
    /// The last thing the server was asked about each guest: one after another, so they come in the order they were meant.
    private var asks: [String: Task<Void, Never>] = [:]
    /// Taken out for good once theirs is here.
    private var dropping: Set<String> = []
    /// When each was taken out. Their recorder needs a moment to stop and to say what is left, so the server doesn't let them go before that.
    private var removedAt: [String: Double] = [:]
    /// When the server was asked last to let them go.
    private var droppedAt: [String: Double] = [:]
    var dropAfter = 8.0
    /// How much is left is only what their page says. The server lets them go when nothing came for this long, or after `dropLatest`, whatever it says.
    var dropStalled = 120.0, dropLatest = 1800.0
    /// When the last new piece of each guest's own recording was saved.
    private var cameAt: [String: Double] = [:]
    /// The page asked to join, so there may be a room to close.
    private var joined = false
    /// The room is being closed.
    private var closing: Task<Void, Never>?
    private(set) var closingRoom = false
    private var giveUp: Task<Void, Never>?
    /// What the guests see of the shared screen.
    let live = LiveScreen()
    /// What you and the guests write to each other.
    let chat = ChatModel()
    /// Each guest's sound meter.
    private var meters: [String: MeterModel] = [:]
    /// How loud you hear each guest, in this call. 1 when it isn't here.
    @Published private(set) var volumes: [String: Double] = [:]
    @Published private(set) var sharing = false {
        didSet { if !sharing, selectedScreen == Self.ownScreen { selectedScreen = nil } }
    }
    private var shared: FromApp.Screen?
    private var resharing: Task<Void, Never>?
    /// Asks the call server. Tests put their own here, so none ever goes out.
    var ask: (URLRequest) async -> Void = { _ = try? await URLSession.shared.data(for: $0) }
    /// The person's call server and its secret, from Settings and the keychain. Tests put made-up ones here.
    var place: () -> CallPlace = { CallModel.place }
    var secret: () -> String? = { CallSecret.held() }
    /// The page that runs the call. Tests put their own here.
    var makePage: (LiveScreen) -> CallPage? = { CallPage(screen: $0) }
    /// The room stays after this call, and its links work again next time. false: it is closed for good.
    private(set) var staysOpen = true
    private var known: [String: String] = [:]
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
        /// Its video was on disk when it was finished, or found again.
        var saved = false
    }
    /// The takes recorded in this call, by name.
    private var takes: [String: Recorded] = [:]
    /// The part being recorded now.
    private var now: (take: String, part: Int)?
    private var stores: [URL: GuestStore] = [:]
    private var bringing: Set<GuestStore.SegmentID> = []
    /// Guests' own recordings that started and aren't in their take yet.
    @Published private var due: Set<GuestStore.SegmentID> = []
    /// How much guests may put on this disk. A long recording at 4K is about 8 GB an hour with its spare copy, so nobody gets to the first by talking.
    /// The second is where OpenCam says that the disk is low, long before your own recording has to stop.
    var limits = GuestStore.Limits(most: 100_000_000_000, free: AppModel.warnBytes, measure: { AppModel.freeSpace($0) })
    /// What was said about a full disk in this call, each once.
    private var saidFull: Set<String> = []
    /// Changes to guests' records, one after another.
    private var queue: Task<Void, Never>?

    /// OpenCam's camera and mic for the call, and the name guests see. Asked when the page is ready.
    var devices: () -> (camera: FromApp.Camera?, mic: FromApp.Mic?, name: String) = { (nil, nil, "") }
    /// The camera and mic the page was told last.
    private(set) var told: (camera: FromApp.Camera?, mic: FromApp.Mic?)?
    /// You muted yourself: guests don't hear you either.
    var muted = false { didSet { if muted != oldValue, joined { page?.send(.mute(mic: muted, camera: nil)) } } }
    var onProblem: (String) -> Void = { _ in }
    var onShow: (String) -> Void = { _ in }
    /// Who asks to come in, and how they look now. They see and hear nothing yet.
    var onKnock: ([CallKnock]) -> Void = { _ in }
    var onFace: (String, NSImage) -> Void = { _, _ in }
    /// The call changed: who is in it, and how. Also when it is over.
    var onState: (String, CallState) -> Void = { _, _ in }
    /// A guest's own recording of a take. true: all of it is here. false: the call is over, and some of it isn't.
    var onArrived: (_ room: String, _ guest: String, _ take: String, Bool) -> Void = { _, _, _, _ in }
    /// Somebody was taken out.
    var onRemoved: (String) -> Void = { _ in }
    /// A take of this room that was recorded before OpenCam was opened: guests can still have some of it.
    var findTake: (String) -> URL? = { _ in nil }
    /// A guest sent a reaction: the emoji, and their name.
    var onReact: (String, String) -> Void = { _, _ in }
    /// A guest's own recording, ready for its take: the movie, the guest, their name, the stretches. true: it is in.
    var onShots: (URL, String, String, [Timeline.Picture]) -> Bool = { _, _, _, _ in false }
    /// A call was opened. A take that is already recording joins it.
    var onStarted: () -> Void = {}
    /// Who has a card in the picture changed.
    var onCards: ([String]) -> Void = { _ in }
    /// The picture has to be laid out again.
    var onLayout: () -> Void = {}

    var isOn: Bool { phase != .off }
    /// Guests can see and hear you, so your camera stays on.
    var isLive: Bool { phase == .on }
    /// Who is in the call now, without whoever was taken out.
    var guests: [CallGuest] { state.guests.filter { !removed.contains($0.id) } }
    /// Their names, for a sentence.
    var names: String { guests.isEmpty ? "your guest" : guests.map { name(of: $0.id) }.formatted(.list(type: .and)) }

    /// Settings, Calls.
    static var place: CallPlace {
        let d = UserDefaults.standard
        func read(_ key: String) -> String { (d.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return CallPlace(server: read("call.server"), key: read("call.key"), site: read("call.site"))
    }

    /// The guest's card size in the picture. nil: it isn't there.
    func size(of guest: String) -> CGSize? {
        guard page != nil, cards.contains(guest) else { return nil }
        return sizes[guest] ?? CGSize(width: 16, height: 9)
    }

    /// What they called themselves. nil: not known.
    func typed(_ guest: String) -> String? { known[guest] }

    func name(of guest: String) -> String {
        let name = known[guest]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Your guest" : name
    }

    /// Where the page draws each guest in its view, as fractions from the top left. nil: in a grid. `round`: in circles.
    /// `over`: back to front, for places that lie over each other, with how round each corner is.
    func place(_ places: [String: CGRect]?, round: Bool = false, over: [CallPage.Tile] = []) {
        let new = places?.isEmpty == false ? places : nil, round = new != nil && round
        guard new != placed.places || round != placed.round || over != tiles else { return }
        (placed, tiles) = ((new, round), over)
        page?.send(.places(new, round: round))
        page?.stack(over)
    }
    private var tiles: [CallPage.Tile] = []

    /// Places go by who came first. Remember arrival order for rejoining, but only show people still here.
    private func seat() {
        let here = guests.map(\.id)
        came += here.filter { !came.contains($0) }
        let new = Array(came.filter(here.contains).prefix(Self.mostCards))
        guard new != cards else { return }
        cards = new
        shown = new.first
        onCards(new)
    }

    // MARK: Starting and ending

    /// What is missing before a guest can come in. nil: nothing.
    var missing: String? {
        guard isAdded() else { return "Guest calls are off. Turn them on in Settings, Add-ons." }
        let place = place()
        if place.server.isEmpty || place.key.isEmpty || !hasSecret() {
            return "Set up calls first: in Settings, Calls, paste your LiveKit address, key and secret."
        }
        return place.problem
    }
    /// Guest calls are an add-on. Off: the Studio records without them.
    var isAdded: () -> Bool = { AddOnStore.shared.isHere(.calls) }
    /// Whether there is a secret, without reading it.
    var hasSecret: () -> Bool = { CallSecret.there }

    /// Goes into a room. With no call server set up it is a room without a call: you can record, and nobody can come in.
    func enter(_ room: String, chat lines: [ChatLine] = []) {
        // Another room is still getting the rest. What isn't here yet stays with that guest, and comes the next time.
        if phase != .off { leave() }
        guard missing == nil else { return chat.show(lines) }
        guard let page = makePage(live) else { return onProblem("This copy of OpenCam has no call page. Build it with Web/build.mjs --app.") }
        open(page, room: room)
        chat.show(lines)
    }

    /// The call is on, in this page.
    func open(_ page: CallPage, room: String = CallNames.newRoom()) {
        page.onMessage = { [weak self] in self?.got($0) }
        self.page = page
        self.room = room
        staysOpen = true
        here = [:]
        counted = []
        removed = []
        dropping = []
        (letIn, wereIn, strangers, heldBack, saidFull, removedAt, droppedAt) = ([:], [], [], [], [], [:], [:])
        (expected, present, drawn) = ([:], [:], [])
        joined = false
        chat.clear()
        chat.there = { [weak self] in self?.guests.map(\.id) ?? [] }
        (came, placed) = ([], (nil, false))
        (meters, volumes) = ([:], [:])
        chat.send = { [weak self] in self?.page?.send($0) }
        phase = .on
        live.onPicture = { [weak self] in self?.page?.send(.picture) }
        state = CallState(room: .connecting)
        onLayout()
        onStarted()
    }

    /// One person's link into a room. The same every time, as everything in it is from their invite. nil: it couldn't be made, and why was said.
    func link(for one: CallRoom.Invite, in room: String) -> String? {
        if let missing { onProblem(missing); return nil }
        guard let secret = secret() else { onProblem("The call's secret isn't in your keychain. Paste it again in Settings, Calls."); return nil }
        let place = place(), host = devices().name, check = GuestEmail.check(one.email, guest: one.guest)
        guard !place.site.isEmpty else {
            // No guest page of their own: the pass goes in the link itself, on the page everyone can use.
            let token = CallToken.waiting(key: place.key, secret: secret, room: room, identity: one.guest, from: one.sent, until: one.until)
            return CallLink.long(page: CallLink.publicPage, server: place.server, token: token, host: host, check: check)
        }
        do {
            let expires = UInt32(min(one.until.timeIntervalSince1970, Double(UInt32.max)))
            return CallLink.short(site: place.site, code: try InviteCode(room: room, guest: one.guest, expires: expires, host: host, check: check).code(secret: secret))
        } catch {
            onProblem("Could not make a guest link: \(error.localizedDescription)")
            return nil
        }
    }

    /// The room's own link, for everybody. The same every time, until New Link. nil: it couldn't be made, and why was said.
    func link(_ link: CallRoom.Link, in room: String) -> String? {
        if let missing { onProblem(missing); return nil }
        guard let secret = secret() else { onProblem("The call's secret isn't in your keychain. Paste it again in Settings, Calls."); return nil }
        let place = place(), host = devices().name
        guard !place.site.isEmpty else {
            // No guest page of their own: everybody is the same one at the door, until OpenCam gives each a pass of their own.
            let token = CallToken.door(key: place.key, secret: secret, door: CallNames.door(room, link.id), identity: CallNames.anybody, now: link.made, until: link.until)
            return RoomLink.long(page: CallLink.publicPage, server: place.server, token: token, host: host, room: room)
        }
        do {
            let expires = UInt32(min(link.until.timeIntervalSince1970, Double(UInt32.max)))
            return CallLink.short(site: place.site, code: try RoomLink.Code(room: room, link: link.id, expires: expires, host: host).code(secret: secret))
        } catch {
            onProblem("Could not make the link: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: The door of the room's link

    /// Lets in the one who waits there now: they get a pass into the call that works once, for two minutes.
    /// `visit`: which time they came to the door. false: it couldn't be made.
    func pass(_ guest: String, visit: String, name: String, door: String) -> Bool {
        guard hasSeat(for: guest), phase == .on, let room, CallNames.isVisitor(guest), !removed.contains(guest), let secret = secret() else { return false }
        let pass = CallToken.letIn(key: place().key, secret: secret, room: room, identity: guest, name: name)
        expected[guest] = Expected(name: name, until: Date().addingTimeInterval(passLasts), not: present[guest] ?? [], door: visit)
        atDoor(guest, door) { CallServer.tell(guest, ["visit": visit, "pass": pass], door: door, server: $0.server, key: $0.key, secret: $1) }
        return true
    }

    /// Whoever came with a long link gets a pass of their own to the same door.
    func ownPass(_ guest: String, visit: String, door: String, room: String, until: Date) {
        guard let secret = secret() else { return }
        let pass = CallToken.door(key: place().key, secret: secret, door: door, identity: guest, until: min(until, Date().addingTimeInterval(CallToken.doorLasts)))
        let keep = RoomLink.keep(guest, room: room, secret: secret)
        atDoor(CallNames.anybody, door) { CallServer.tell(CallNames.anybody, ["visit": visit, "door": pass, "keep": keep], door: door, server: $0.server, key: $0.key, secret: $1) }
    }

    /// Sends somebody away from the door. A pass they got a moment ago is worth nothing any more.
    func turnAway(_ guest: String, door: String) {
        expected[guest] = nil
        atDoor(guest, door) { CallServer.remove(guest: guest, room: door, server: $0.server, key: $0.key, secret: $1) }
    }

    /// Everybody who waits there is told that the link doesn't work any more. A pass somebody got there a moment ago is worth nothing.
    func closeDoor(_ door: String) {
        if let room, door.hasPrefix(CallNames.door(room, "")) { expected = [:] }
        guard missing == nil else { return }
        atDoor("", door) { CallServer.close(room: door, server: $0.server, key: $0.key, secret: $1) }
    }

    /// Asks the page to draw how somebody at the door looks. OpenCam itself never opens a stranger's picture. false: there is no page yet.
    func draw(_ guest: String, _ face: String) -> Bool {
        guard phase == .on, state.room == .connected, let page else { return false }
        drawn.insert(guest)
        page.send(.face(guest: guest, data: face))
        return true
    }

    private func atDoor(_ guest: String, _ door: String, _ what: (CallPlace, String) -> URLRequest?) {
        guard let secret = secret(), let request = what(place(), secret) else { return }
        inOrder(door + "/" + guest, request)
    }

    // MARK: The door

    /// Gives somebody who waits the call.
    func admit(_ guest: String, visit: String = "") {
        guard hasSeat(for: guest) else { return }
        // The page first, so it knows them when they come.
        letIn[guest] = visit
        wereIn.insert(guest)
        page?.send(.letIn(letIn))
        tell(guest) { CallServer.admit(guest: guest, room: $0, server: $1.server, key: $1.key, secret: $2) }
    }

    /// Sends away somebody who waits. They can ask again.
    func drop(_ guest: String) {
        expected[guest] = nil
        forget(guest)
        letGo(guest)
    }

    /// They have to be let in again.
    func forget(_ guest: String) { if letIn.removeValue(forKey: guest) != nil { page?.send(.letIn(letIn)) } }

    private func letGo(_ guest: String) { tell(guest) { CallServer.remove(guest: guest, room: $0, server: $1.server, key: $1.key, secret: $2) } }

    private func quiet(_ guest: String) { tell(guest) { CallServer.quiet(guest: guest, room: $0, server: $1.server, key: $1.key, secret: $2) } }

    private func tell(_ guest: String, _ what: (String, CallPlace, String) -> URLRequest?) {
        guard let room, joined, let secret = secret(), let request = what(room, place(), secret) else { return }
        inOrder(guest, request)
    }

    private func inOrder(_ whom: String, _ request: URLRequest) {
        let before = asks[whom]
        asks[whom] = Task { [ask] in
            await before?.value
            await ask(request)
        }
    }

    /// Only who you let in is in the call, whatever pass somebody has. The call server renews a pass for as long as the link it began with works,
    /// so one from last week can still be good. Whoever comes with one is cut off at once and let go, and their page brings them to the door.
    private func atTheDoor(_ all: CallState) -> CallState {
        let people = all.guests.map { ($0.id, $0.visit) } + all.waiting.map { ($0.id, $0.visit) }
        present = Dictionary(grouping: people, by: \.0).mapValues { Set($0.map(\.1)) }
        // Here again as another visit: the last one is over, and so is what you said about it.
        for (id, visit) in people where letIn[id] != nil && letIn[id] != visit { forget(id) }
        expect(people)
        var new = all, here: Set<String> = []
        new.guests = all.guests.filter { letIn[$0.id] != nil }
        for i in new.guests.indices { new.guests[i].name = labels[new.guests[i].id] ?? CallNames.clean(new.guests[i].name) }
        for i in new.waiting.indices { new.waiting[i].name = labels[new.waiting[i].id] ?? CallNames.clean(new.waiting[i].name) }
        // Whoever comes by the room's link waits at its door, never in the call. One who does has a pass that was used, or is too old.
        let lost = all.waiting.filter { letIn[$0.id] == nil && ($0.id == CallNames.anybody || CallNames.isVisitor($0.id)) }
        new.waiting.removeAll { one in lost.contains(one) }
        func first(_ what: String, _ id: String, _ visit: String) -> Bool {
            let mark = "\(what)/\(id)/\(visit)"
            here.insert(mark)
            return heldBack.insert(mark).inserted
        }
        strangers = Set(all.guests.map(\.id) + lost.map(\.id)).subtracting(letIn.keys)
        for (id, visit) in all.guests.map({ ($0.id, $0.visit) }) + lost.map({ ($0.id, $0.visit) }) where strangers.contains(id) && first("in", id, visit) {
            quiet(id)
            letGo(id)
        }
        // Somebody who only says that they wait may have such a pass too.
        for one in new.waiting where (letIn[one.id] == nil || removed.contains(one.id)) && first("waits", one.id, one.visit) {
            tell(one.id) { CallServer.wait(guest: one.id, room: $0, server: $1.server, key: $1.key, secret: $2) }
        }
        // Whoever was taken out and is still there.
        for one in new.guests where removed.contains(one.id) { dropSoon(one.id) }
        heldBack.formIntersection(here)
        if strangers.isEmpty {
            insisting?.cancel()
            insisting = nil
        } else if insisting == nil {
            insisting = Task { [weak self, insistAfter] in
                while true {
                    try? await Task.sleep(for: .seconds(insistAfter))
                    guard !Task.isCancelled, let self else { return }
                    for one in self.strangers { self.letGo(one) }
                }
            }
        }
        return new
    }

    /// The first time somebody you let in at the door shows up in the call, that visit is the one you let in, and nobody else can come with the same pass.
    private func expect(_ people: [(String, String)]) {
        expected = expected.filter { $0.value.until > Date() }
        var came = false
        for (id, visit) in people {
            guard letIn[id] == nil, !visit.isEmpty, !removed.contains(id), let one = expected[id], !one.not.contains(visit) else { continue }
            expected[id] = nil
            letIn[id] = visit
            wereIn.insert(id)
            (labels[id], known[id]) = (one.name, one.name)
            came = true
            onCame(id, one.door)
        }
        if came { page?.send(.letIn(letIn)) }
    }

    /// The room is closed: whoever opens its link is told, and nobody is left in it.
    func closeForGood(_ id: String) {
        if id == room, phase != .off {
            staysOpen = false
            page?.send(.end(open: false))
            return
        }
        let place = place()
        guard missing == nil, let secret = secret(), let mark = CallServer.markClosed(room: id, server: place.server, key: place.key, secret: secret),
              let close = CallServer.close(room: id, server: place.server, key: place.key, secret: secret) else { return }
        Task { [ask] in
            await ask(mark)
            // The word goes out before the room does.
            try? await Task.sleep(for: .seconds(0.5))
            await ask(close)
        }
    }

    /// The camera or mic may have changed, come on or gone off. The guests get what there is now.
    func devicesChanged() {
        guard phase == .on, joined, let page else { return }
        let d = devices()
        if let told, told.camera == d.camera, told.mic == d.mic { return }
        told = (d.camera, d.mic)
        page.send(.devices(camera: d.camera, mic: d.mic))
    }

    /// Ends the call for everyone. What guests still have keeps coming, and the call closes once they are done.
    /// `open`: the room stays, and their links work again next time.
    func end(open: Bool = true) {
        guard phase == .on else { return }
        staysOpen = open
        page?.send(.end(open: open))
        phase = .ending
        let began = ProcessInfo.processInfo.systemUptime
        // A page that says there is more but sends nothing doesn't keep the call from ending. What is left stays with that guest.
        Task { [weak self, room, dropStalled] in
            while let self, self.phase == .ending, self.room == room {
                if ProcessInfo.processInfo.systemUptime - max(began, self.cameAt.values.max() ?? 0) >= dropStalled { return self.leave() }
                try? await Task.sleep(for: .seconds(min(5, dropStalled / 4)))
            }
        }
        doneSending()
    }

    /// Takes one guest out. They are told, they see and hear nobody from now on, and what they recorded keeps coming. Then the server lets them go.
    func remove(_ guest: String) {
        guard isOn, CallNames.isGuest(guest), !removed.contains(guest) else { return }
        page?.send(.remove(guest: guest))
        screenPreviewOrder.removeAll { $0 == guest }
        screenPreviews[guest] = nil
        removed.insert(guest)
        expected[guest] = nil
        onRemoved(guest)
        removedAt[guest] = ProcessInfo.processInfo.systemUptime
        // The server does it, so it holds whatever their page does.
        quiet(guest)
        let had = cards
        seat()
        if cards != had { onLayout() }
        dropSoon(guest)
    }

    /// Their page goes by itself. This is for one that doesn't.
    private func dropSoon(_ guest: String) {
        guard dropping.insert(guest).inserted else { return }
        Task { [weak self, dropAfter] in
            repeat {
                try? await Task.sleep(for: .seconds(dropAfter + 0.05))
                self?.dropDone()
            } while self?.dropping.contains(guest) == true
        }
    }

    /// Whoever was taken out and has nothing left to send, or says so but sends nothing.
    private func dropDone() {
        guard joined else { return }
        let now = ProcessInfo.processInfo.systemUptime
        for guest in dropping {
            let out = removedAt[guest] ?? 0, quiet = now - max(out, cameAt[guest] ?? 0)
            guard now - out >= dropAfter, (left[guest] ?? 0) == 0 || quiet >= dropStalled || now - out >= dropLatest else { continue }
            guard state.guests.contains(where: { $0.id == guest }) else { dropping.remove(guest); continue }
            // Asked again now and then for as long as they are there.
            guard now - (droppedAt[guest] ?? 0) >= dropAfter else { continue }
            droppedAt[guest] = now
            letGo(guest)
        }
    }

    /// Everything of the call is over: the room is closed, and what came is in its take.
    func settled() async {
        await closing?.value
        await queue?.value
    }

    func meter(of guest: String) -> MeterModel {
        if let one = meters[guest] { return one }
        let new = MeterModel()
        meters[guest] = new
        return new
    }

    /// Only for your ears: their recording stays as it is.
    func setVolume(_ v: Double, of guest: String) {
        volumes[guest] = v
        page?.send(.guestVolume(guest: guest, v))
    }

    /// Turns the mic off for one guest, or everyone but you.
    func hush(_ guest: String? = nil) { if phase == .on { page?.send(.hush(guest: guest)) } }

    /// A new message in your mail app, with the link in it. You send it. `email` empty: the room's own link, and you type who it goes to.
    static func mail(_ link: String, to email: String, host: String) -> URL? { mail(link, to: email, host: host, personal: !email.isEmpty) }

    /// The room's one link, to several people at once.
    static func mail(_ link: String, to people: [String], host: String) -> URL? { mail(link, to: people.joined(separator: ","), host: host, personal: false) }

    /// `personal`: the link is only for that address.
    private static func mail(_ link: String, to email: String, host: String, personal: Bool) -> URL? {
        // A + or & in the link must arrive as it is.
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func safe(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        let who = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let what = personal ? "link to record with \(who.isEmpty ? "me" : who)" : "link to my room"
        let body = "Here is \(personal ? "your" : "the") \(what):\n\n\(link)\n\nOpen it in Chrome on a computer, and wear headphones. "
            + (personal ? "The link is only for you: the page asks for this email address, and then I let you in." : "Then I let you in.")
        // Several people don't see each other's address.
        let all = email.split(separator: ",").map { safe(String($0)) }
        return URL(string: "mailto:\(all.count > 1 ? "?bcc=\(all.joined(separator: ","))&" : "\(all.first ?? "")?")subject=\(safe("\(personal ? "Your" : "The") \(what)"))&body=\(safe(body))")
    }

    /// You sent a reaction.
    func react(_ emoji: String) { if phase == .on { page?.send(.react(emoji: emoji, but: nil)) } }

    /// You wrote something in the chat. `to`: one guest, or everyone.
    func say(_ text: String, to guest: String?) -> Bool {
        guard phase == .on, state.room == .connected else { return false }
        return chat.say(text, to: guest, as: devices().name)
    }

    // MARK: The shared screen

    /// What is shared changed. nil: nothing is. `crop`: the part of it with something in it.
    func share(_ size: CGSize?, crop: CGRect?) {
        resharing?.cancel()
        guard let size else {
            shared = nil
            sharing = false
            live.stop()
            page?.send(.screen(nil))
            return
        }
        let fit = LiveScreen.size(of: size, crop: crop)
        let new = FromApp.Screen(url: LiveScreen.path, width: Int(fit.width), height: Int(fit.height), fps: LiveScreen.fps)
        guard new != shared else { return }
        let first = shared == nil
        sharing = true
        // A window being resized changes many times: the last size counts. Until then the new picture goes out in the old shape.
        resharing = Task { [weak self] in
            if !first {
                try? await Task.sleep(for: .seconds(0.6))
                guard !Task.isCancelled else { return }
            }
            self?.shared = new
            self?.page?.send(.screen(new))
        }
    }

    /// Leaves now. What came is kept, and what can be played goes into its take.
    func leave() {
        guard phase != .off else { return }
        page?.send(.leave(open: staysOpen))
        giveUp?.cancel()
        giveUp = nil
        closeRoom()
        let was = room, unsent = Set(left.keys)
        if let was { onState(was, CallState(room: .idle)) }
        // A moment to say goodbye, then the camera and mic are let go.
        let closing = page
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            closing?.close()
        }
        page = nil
        phase = .off
        screenPreviewOrder.removeAll()
        screenPreviews = [:]
        state = CallState(room: .idle)
        room = nil
        left = [:]
        removed = []
        (expected, present, drawn) = ([:], [:], [])
        dropping = []
        strangers = []
        insisting?.cancel()
        insisting = nil
        shared = nil
        sharing = false
        resharing?.cancel()
        live.stop()
        measuring?.cancel()
        measuring = nil
        pageOffset = nil
        (came, placed) = ([], (nil, false))
        (cards, shown) = ([], nil)
        onCards([])
        onLayout()
        let all = Array(takes.keys)
        later { [weak self] in
            // What the log says first: putting a long recording in a take can be cut short by quitting.
            for take in all { await self?.checkArrived(take, room: was, unsent: unsent, over: true) }
            for take in all { await self?.bringAll(take, anyway: true) }
        }
    }

    private func doneSending() {
        dropDone()
        guard phase == .ending else { return }
        if state.room == .disconnected { return leave() }
        if state.guests.isEmpty, left.isEmpty { return leave() }
        // They are here and sending: it takes as long as it takes.
        guard state.guests.isEmpty || left.isEmpty else {
            giveUp?.cancel()
            giveUp = nil
            return
        }
        // Somebody dropped out with some of theirs still to come, and gets a moment to come back.
        // Or they are here with nothing to send, and their page doesn't close by itself.
        guard giveUp == nil else { return }
        giveUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            guard !Task.isCancelled else { return }
            self?.leave()
        }
    }

    /// Seconds a guest who drops out while the call ends has to come back with the rest.
    private static let patience = 20.0

    /// Closes the room on the server, a moment after the page said goodbye. A guest whose page missed that is told by this.
    private func closeRoom() {
        guard joined, let room, let secret = secret() else { return }
        joined = false
        let place = self.place()
        guard let request = CallServer.close(room: room, server: place.server, key: place.key, secret: secret) else { return }
        let mark = staysOpen ? nil : CallServer.markClosed(room: room, server: place.server, key: place.key, secret: secret)
        closingRoom = true
        let before = closing
        closing = Task { [ask, weak self] in
            await before?.value
            if let mark { await ask(mark) }
            try? await Task.sleep(for: .seconds(0.8))
            await ask(request)
            self?.closingRoom = false
        }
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
        t.saved = FileManager.default.fileExists(atPath: t.movie.path)
        t.thrown = thrown
        takes[take] = t
        keepParts(take)
        guard !thrown else { return }
        // With the call already left, nothing more is coming: what came is used.
        let anyway = phase == .off
        let room = room, unsent = Set(left.keys)
        later { [weak self] in
            await self?.bringAll(take, anyway: anyway)
            await self?.checkArrived(take, room: room, unsent: unsent, over: anyway)
        }
    }

    /// Who has a part of this take still on its way to this Mac, or going into it. nil: nobody, as far as this call knows.
    /// Somebody who dropped out and sends nothing doesn't count: if the take is deleted, their page keeps what it has.
    func coming(_ take: String) -> String? {
        guard let t = takes[take], !t.thrown, !gone(t) else { return nil }
        return due.first { s in
            s.take == take && (s.guest.hasPrefix(Guest.screenPrefix) || phase == .off || bringing.contains(s) || left[s.guest] != nil || state.guests.contains { $0.id == s.guest })
        }.map { name(of: $0.guest) }
    }

    /// A finished take that isn't where it was: it was deleted. Nothing more is written for it, so it isn't half made again.
    private func gone(_ t: Recorded) -> Bool { t.saved && !t.thrown && !FileManager.default.fileExists(atPath: t.movie.path) }

    // MARK: What the page says

    private func got(_ message: ToApp) {
        switch message {
        case .ready:
            // The same room can still be closing from the last time.
            guard closingRoom, let closing, let page else { return connect() }
            Task { [weak self] in
                await closing.value
                if self?.page === page { self?.connect() }
            }
        case let .state(all):
            let before = guests
            let new = atTheDoor(all)
            state = new
            screenPreviewOrder.removeAll { id in !guests.contains { $0.id == id } }
            screenPreviews = screenPreviews.filter { id, _ in guests.contains { $0.id == id } }
            for g in new.guests where !g.name.isEmpty { known[g.id] = g.name }
            seat()
            if phase == .on, new.room == .connected {
                let departed = before.filter { old in !guests.contains { $0.id == old.id } }
                if !departed.isEmpty {
                    onShow(departed.map { name(of: $0.id) }.joined(separator: ", ") + " left")
                }
            }
            left = left.filter { $0.value > 0 }
            if let room { onState(room, new) }
            if phase == .on { onKnock(new.waiting) }
            onLayout()
            doneSending()
        case let .clock(guest, offset, _):
            guard letIn[guest] != nil else { return }
            guestClocks[guest] = offset
        case let .guestRecording(s):
            guard letIn[s.guest] != nil else { return }
            started(s)
        case .guestStopped:
            break
        case let .screenPreview(guest, picture):
            guard phase == .on, guests.contains(where: { $0.id == guest }) else { return }
            if picture.isEmpty {
                screenPreviewOrder.removeAll { $0 == guest }
                screenPreviews[guest] = nil
            } else if let image = NSImage(data: picture) {
                if screenPreviews[guest] == nil { screenPreviewOrder.insert(guest, at: 0) }
                screenPreviews[guest] = image
            }
        case var .screenPiece(p):
            // Only our host page generates these. Finish queued pieces after departure.
            guard wereIn.contains(p.guest), let take = takes[p.take], !take.thrown,
                  take.parts.contains(where: { $0.part == p.part }) else { return }
            let owner = p.guest
            p.guest = Guest.screenPrefix + owner.dropFirst(6)
            guard CallNames.isGuest(p.guest) else { return }
            known[p.guest] = name(of: owner) + "'s screen"
            p.kind = .full
            keep(p, screen: true)
        case let .piece(p):
            guard letIn[p.guest] != nil || (p.kind == .backup && wereIn.contains(p.guest)) else { return }
            keep(p)
        case let .upload(guest, _, bytes, _):
            guard letIn[guest] != nil else { return }
            let was = left[guest]
            left[guest] = bytes > 0 ? bytes : nil
            if was != nil, bytes == 0 { checkArrived(of: guest) }
            doneSending()
        case let .chat(guest, text, only):
            guard letIn[guest] != nil, !removed.contains(guest) else { return }
            chat.got(text, from: guest, name: name(of: guest), only: only)
        case let .levels(all):
            for (guest, level) in all where letIn[guest] != nil {
                let db = level > 0 ? Float(20 * log10(level)) : -100
                meter(of: guest).update(peak: db, rms: db)
            }
        case let .react(guest, emoji):
            guard letIn[guest] != nil, !removed.contains(guest), Reaction.all.contains(emoji) else { return }
            page?.send(.react(emoji: emoji, but: guest))
            onReact(emoji, name(of: guest))
        case let .knock(guest, picture):
            if phase == .on, drawn.contains(guest) || state.waiting.contains(where: { $0.id == guest }), let face = NSImage(data: picture) { onFace(guest, face) }
        case let .error(code, text, guest):
            let who = guest.map { name(of: $0) + ": " } ?? ""
            onProblem(code == "connect" ? "Could not join the call: \(text) Check the address, key and secret in Settings, Calls." : "The call: \(who)\(text)")
        case let .log(text):
            NSLog("OpenCam call: %@", text)
        }
    }

    private func connect() {
        guard let page, let room else { return }
        guard let secret = secret() else { return onProblem("The call's secret isn't in your keychain. Paste it again in Settings, Calls.") }
        let place = self.place(), d = devices()
        let token = CallToken.host(key: place.key, secret: secret, room: room, name: d.name)
        joined = true
        if muted { page.send(.mute(mic: true, camera: nil)) }
        told = (d.camera, d.mic)
        page.send(.letIn(letIn))
        page.send(.connect(server: place.server, token: token, camera: d.camera, mic: d.mic, fit: .cover, name: d.name))
        if let shared { page.send(.screen(shared)) }
        if let places = placed.places {
            page.send(.places(places, round: placed.round))
            page.stack(tiles)
        }
        for guest in removed { page.send(.remove(guest: guest)) }
        if phase == .ending { page.send(.end(open: staysOpen)) }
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
        guard var t = takes[s.take] ?? earlier(s.take), !gone(t) else { return }
        due.insert(.init(kind: .full, take: s.take, guest: s.guest, part: s.part, segment: s.segment))
        t.guests.insert(s.guest)
        takes[s.take] = t
        if s.width > 0, s.height > 0, sizes[s.guest] != CGSize(width: s.width, height: s.height) {
            sizes[s.guest] = CGSize(width: s.width, height: s.height)
            onLayout()
        }
        let store = storage(for: t.movie), name = known[s.guest] ?? "", room = room ?? ""
        later { [weak self] in
            guard let self else { return }
            let offset = await self.offset(), parts = self.takes[s.take]?.parts ?? [], movie = self.takes[s.take]?.movie.lastPathComponent
            do {
                try await store.change(take: s.take, guest: s.guest, name: name, room: room) { r in
                    if !name.isEmpty { r.name = name }
                    r.movie = movie
                    // Empty for a take from before OpenCam was opened: they are written down already.
                    if !parts.isEmpty { r.parts = parts }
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

    /// A take of this room from another day, or from before OpenCam was opened again.
    private func earlier(_ take: String) -> Recorded? {
        guard now?.take != take, let movie = findTake(take) else { return nil }
        let one = Recorded(movie: movie, finished: true, saved: FileManager.default.fileExists(atPath: movie.path))
        takes[take] = one
        return one
    }

    /// A piece of a guest's recording. Saved, then answered, so the guest lets it go only once it's on this Mac.
    private func keep(_ p: Piece, screen: Bool = false) {
        // Not from a take of this call: the guest keeps it.
        // Nor for a take that was deleted: put it back, and it comes.
        guard var t = takes[p.take] ?? earlier(p.take), !gone(t) else { return }
        if p.kind == .full, !t.guests.contains(p.guest) {
            t.guests.insert(p.guest)
            takes[p.take] = t
        }
        // Many come at a time only when somebody means to, or the disk is stuck. It isn't answered, so it comes again.
        let size = Int64(p.data.count), waits = saving[p.guest] ?? (0, 0)
        guard waits.pieces < savingMost.pieces, waits.bytes + size <= savingMost.bytes else { return }
        saving[p.guest] = (waits.pieces + 1, waits.bytes + size)
        let movie = t.movie, store = storage(for: movie), id = GuestStore.SegmentID(kind: p.kind, take: p.take, guest: p.guest, part: p.part, segment: p.segment)
        // The call's copy is timed by the host page itself.
        let onHost = screen || p.kind == .backup
        let started = p.seq != 0 ? nil : onHost ? p.at : guestClocks[p.guest].map { p.at + $0 }
        Task { [weak self] in
            defer { if let now = self?.saving[p.guest] { self?.saving[p.guest] = now.pieces > 1 ? (now.pieces - 1, now.bytes - size) : nil } }
            do {
                let saved = try await store.save(p)
                guard let self else { return }
                if p.kind == .full, saved == .new, !p.final { self.due.insert(id) }
                if p.kind == .full, saved == .new { self.cameAt[p.guest] = ProcessInfo.processInfo.systemUptime }
                if p.kind == .full, self.counted.insert(p.guest + "/" + p.key).inserted { self.here[p.guest, default: 0] += p.data.count }
                if !screen, p.kind == .full { self.page?.send(.ack(guest: p.guest, key: p.key)) }
                if let started { self.noteStart(id, hostPage: started, of: movie) }
                if p.final { self.ended(id) }
            } catch let full as GuestStore.Full {
                self?.isFull(full, p)
            } catch {
                self?.onProblem("Your guest's recording could not be saved: \(error.localizedDescription)")
            }
        }
    }

    /// It wasn't saved, and their page isn't told that it was. So it stays with them, and comes again while there is a call.
    private func isFull(_ why: GuestStore.Full, _ p: Piece) {
        if p.guest.hasPrefix(Guest.screenPrefix) {
            if saidFull.insert("screen/\(p.take)/\(p.guest)").inserted {
                onProblem("Could not save more of \(name(of: p.guest)). Check available disk space. The guest has no local screen copy.")
            }
            return
        }
        guard saidFull.insert(why == .disk ? "disk" : "\(p.take)/\(p.guest)").inserted else { return }
        func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        onProblem(why == .disk
            ? "This Mac has less than \(size(limits.free)) free, so guests' recordings wait on their own computers. Free some space during the call, and they come by themselves."
            : "\(name(of: p.guest)) sent more than \(size(Int64(limits.most))) for one take, so OpenCam stopped saving it. What came is kept, and the rest stays on their computer.")
    }

    /// When the start of a segment wasn't heard, its first piece says it, on the guest's clock. For the call's copy that is the only word of it.
    private func noteStart(_ id: GuestStore.SegmentID, hostPage at: Double, of movie: URL) {
        let store = storage(for: movie), name = known[id.guest] ?? "", room = room ?? ""
        later { [weak self] in
            guard let self, let offset = await self.offset() else { return }
            let parts = self.takes[id.take]?.parts ?? []
            _ = try? await store.change(take: id.take, guest: id.guest, name: name, room: room) { r in
                r.movie = r.movie ?? movie.lastPathComponent
                if r.parts.isEmpty { r.parts = parts }
                r.segment(id.part, id.segment) { g in
                    let at = (at - offset) / 1000
                    if id.kind == .backup { g.backupAt = g.backupAt ?? at } else { g.at = g.at ?? at }
                }
            }
        }
    }

    /// The last piece of a segment came.
    private func ended(_ id: GuestStore.SegmentID) {
        guard let t = takes[id.take] else { return }
        let store = storage(for: t.movie)
        if id.kind == .backup {
            // The call quality copy: joined and kept beside the guest's own, as a spare.
            let name = known[id.guest] ?? "", room = room ?? ""
            later { [weak self] in
                do {
                    guard let joined = try await store.join(id) else { return }
                    let parts = self?.takes[id.take]?.parts ?? []
                    try await store.change(take: id.take, guest: id.guest, name: name, room: room) { r in
                        // A guest whose browser records nothing has only this to say which movie it goes with, and where.
                        r.movie = r.movie ?? t.movie.lastPathComponent
                        if !parts.isEmpty { r.parts = parts }
                        r.segment(id.part, id.segment) { $0.backup = joined.lastPathComponent }
                    }
                } catch {
                    self?.onProblem("The call's copy of your guest could not be joined: \(error.localizedDescription)")
                }
            }
            return
        }
        guard t.finished, !t.thrown else { return }
        later { [weak self] in await self?.bring(id, t.movie, anyway: false) }
        checkArrived(of: id.guest)
    }

    private func checkArrived(of guest: String) {
        let all = takes.filter { $0.value.finished && !$0.value.thrown && $0.value.guests.contains(guest) }.keys, room = room
        later { [weak self] in
            guard let self else { return }
            for take in all.sorted() { await checkArrived(take, room: room, unsent: Set(left.keys), over: false) }
        }
    }

    /// Says when all of a guest's own recording of a take is here, or, once the call is over, that some of it isn't.
    private func checkArrived(_ take: String, room: String?, unsent: Set<String>, over: Bool) async {
        guard let t = takes[take], t.finished, !t.thrown else { return }
        let store = storage(for: t.movie)
        for guest in t.guests.sorted() where !guest.hasPrefix(Guest.screenPrefix) {
            guard let record = await store.record(take: take, guest: guest) else { continue }
            var all = Set(await store.segments(take: take, guest: guest, kind: .full))
            // One with only the call's copy isn't a recording of theirs: the two are counted apart.
            for s in record.segments where s.at != nil || s.mime != nil { all.insert(.init(kind: .full, take: take, guest: guest, part: s.part, segment: s.segment)) }
            var whole = !all.isEmpty && !unsent.contains(guest)
            for id in all where whole { whole = await store.pieces(id)?.whole == true }
            // The call saw them in a part that nothing of their own is from.
            for id in await store.segments(take: take, guest: guest, kind: .backup) where whole && !all.contains(where: { $0.part == id.part }) {
                whole = await store.pieces(id)?.bytes == 0
            }
            guard whole || over, let place = record.room.isEmpty ? room : record.room else { continue }
            onArrived(place, guest, take, whole)
        }
    }

    // MARK: Into the take

    private func bringAll(_ take: String, anyway: Bool) async {
        guard let t = takes[take], t.finished, !t.thrown else { return }
        let store = storage(for: t.movie)
        for guest in t.guests.sorted() {
            for id in await store.segments(take: take, guest: guest, kind: .full) { await bring(id, t.movie, anyway: anyway) }
        }
        // Nothing more is coming.
        if anyway { due = due.filter { $0.take != take } }
    }

    /// A whole segment becomes a movie in the project, lined up and put in the take. Once.
    private func bring(_ id: GuestStore.SegmentID, _ movie: URL, anyway: Bool) async {
        guard !bringing.contains(id) else { return }
        bringing.insert(id)
        defer { bringing.remove(id) }
        let store = storage(for: movie), who = name(of: id.guest)
        if let t = takes[id.take], gone(t) { due.remove(id); return }
        guard let record = await store.record(take: id.take, guest: id.guest) else { return }
        guard record.segments.first(where: { $0.part == id.part && $0.segment == id.segment })?.added == nil else { due.remove(id); return }
        do {
            guard let joined = try await store.join(id, anyway: anyway) else { return }
            defer { due.remove(id) }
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
            due.remove(id)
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
        let s = GuestStore(root: root, limits: limits)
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
