import Call
import Combine
import Foundation

/// Somebody is in the room with you: a recording starts by itself, and while nothing records, the pill, the menu bar and the
/// Studio say so. All of them ask here, so they never say different things. What shows is worked out when it is asked for.
@MainActor
final class NotRecording: ObservableObject {
    /// What is said about whoever came.
    enum Notice: Equatable {
        case not(String), started(String)
        var words: String { switch self { case let .not(words), let .started(words): words } }
    }

    static let startsKey = "call.startsRecording"
    /// Settings, Calls: a recording starts when a guest comes in. On until it is turned off. Tests answer themselves.
    var starts: () -> Bool = { UserDefaults.standard.object(forKey: NotRecording.startsKey) as? Bool ?? true }
    /// How long it says that a recording started by itself. The red dot and the time stay.
    var startedFor = 10.0

    unowned let app: AppModel
    /// Who needs no notice any more, one for each time they came: it was closed, or a take ran while they were there.
    private var handled: Set<String> = []
    /// Who a start was tried for, so one that failed isn't tried over and over.
    private var tried: Set<String> = []
    /// Goes up each time you go into a room or out of it.
    private var visit = 0
    /// The visit the running take is in.
    private var takeVisit: Int?
    /// A take was stopped or cancelled in this visit to the room. From then on only you start one.
    private var ended = false
    /// Why the last start gave no take.
    private var why: String?
    /// "Ana is here. Recording.", for a moment.
    private var began: String?
    private var beganEnds: Task<Void, Never>?, attempt: Task<Void, Never>?
    private var watching: Set<AnyCancellable> = []
    private var last: (isOn: Bool, notice: Notice?) = (false, nil)

    init(_ app: AppModel) {
        self.app = app
        // These two at once, or a take that is stopped as soon as it began is missed.
        app.$state.dropFirst().sink { [weak self] new in
            MainActor.assumeIsolated {
                if new != .recording { self?.began = nil }
                self?.took(new == .recording || new == .paused)
            }
        }.store(in: &watching)
        app.rooms.$here.removeDuplicates().dropFirst().sink { [weak self] _ in MainActor.assumeIsolated { self?.wentIn() } }.store(in: &watching)
        // Values are sent just before they change, so each is looked at a moment later.
        func watch<T>(_ what: Published<T>.Publisher) {
            what.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.look() } }.store(in: &watching)
        }
        watch(app.$state)
        watch(app.$warming)
        watch(app.$over)
        watch(app.$placing)
        watch(app.$countdown)
        watch(app.call.$phase)
        watch(app.call.$state)
        watch(app.present.$phase)
    }

    /// Who is in the call. Whoever waits at the door isn't.
    private var here: [CallGuest] { app.call.isLive ? app.call.guests : [] }
    private func key(_ one: CallGuest) -> String { "\(one.id)/\(one.visit)" }

    /// Somebody is here, and no take runs. A paused take is a take.
    var isOn: Bool { !app.isTaking && !here.isEmpty }

    /// What to say about whoever came in. That nothing records stays until Record is pressed, it is closed, or they are gone.
    /// While a take starts it waits: if it can't start, it is there again, with the reason.
    var notice: Notice? {
        if app.isTaking { return began.map(Notice.started) }
        guard app.state == .idle, !app.hasTake, !app.warming, !app.present.startingTake, app.present.phase != .starting else { return nil }
        let who = here.filter { !handled.contains(key($0)) }
        guard !who.isEmpty else { return nil }
        return .not([names(who), "You're not recording.", why].compactMap { $0 }.joined(separator: " "))
    }

    private func names(_ who: [CallGuest]) -> String {
        "\(who.map { app.call.name(of: $0.id) }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) \(who.count == 1 ? "is" : "are") here."
    }

    /// Record, the way it is pressed where you are.
    func record() { if app.present.isOn { app.present.record() } else { app.recordNew() } }

    /// Pause in the notice. A paused take goes on only when you say so.
    func pause() { if app.state == .recording { app.togglePause() } }

    /// The notice's x. Somebody else who comes in is said again.
    func close() {
        if app.isTaking { began = nil } else { handled.formUnion(here.map(key)) }
        why = nil
        look()
    }

    /// Record gave no take. false: nobody is here, so it is said the usual way.
    func failed(_ why: String) -> Bool {
        guard isOn else { return false }
        self.why = why
        handled = []
        look()
        return true
    }

    // MARK: By itself

    private func took(_ taking: Bool) {
        if taking { takeVisit = visit } else if let was = takeVisit {
            if was == visit, app.rooms.here != nil { ended = true }
            takeVisit = nil
        }
    }

    /// Into a room, or out of it: everything counts afresh.
    private func wentIn() {
        visit += 1
        (ended, tried, handled, why) = (false, [], [], nil)
        if app.isTaking { takeVisit = visit }
    }

    /// Whether Record would start a new take now. Else it is looked at again when that changes.
    private var isFree: Bool {
        app.state == .idle && !app.hasTake && !app.warming && !app.placing && app.over == nil && app.countdown == nil && !app.present.startingTake && app.present.phase != .starting
    }

    /// The one place that hears of a guest who came, and of a take that started or ended.
    func look() {
        let who = here, keys = Set(who.map(key))
        if app.isTaking {
            // Whoever is here in a take is recorded, so there is no notice about them when it ends. The words on the pill stay.
            handled.formUnion(keys)
            tried.formUnion(keys)
            why = nil
        } else if !ended, !keys.isSubset(of: tried) {
            if !starts() { tried.formUnion(keys) } else if isFree {
                tried.formUnion(keys)
                begin(who)
            }
        }
        let now = (isOn: isOn, notice: notice)
        guard now != last else { return }
        last = now
        objectWillChange.send()
    }

    /// The same as Record, once for whoever came. It ends in a take, or in a notice that says why not.
    private func begin(_ who: [CallGuest]) {
        let words = names(who) + " Recording.", presenting = app.present.isOn
        (why, app.problem) = (nil, nil)
        record()
        attempt?.cancel()
        attempt = nil
        if app.isTaking { return started(words) }
        attempt = Task { [weak self] in
            // The camera can take some seconds.
            while let self, !app.isTaking, app.warming || app.present.startingTake {
                if here.isEmpty { takeBack() }
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
            }
            self?.settled(words, who, presenting)
        }
    }

    private func settled(_ words: String, _ who: [CallGuest], _ presenting: Bool) {
        attempt = nil
        if app.isTaking { return started(words) }
        guard why == nil else { return }
        if let problem = app.problem, failed(problem) {
            app.problem = nil
        } else if here.isEmpty || presenting && !app.present.isOn {
            // They left before it began, or presenter mode took it along: it is tried again, for whoever is here.
            tried.subtract(who.map(key))
        } else {
            // Record was pressed again while the camera warmed up, which takes it back.
            ended = true
        }
        look()
    }

    /// A room with nobody in it never records.
    private func takeBack() { if app.present.startingTake { app.present.stopStarting() } else if app.warming { app.record() } }

    private func started(_ words: String) {
        began = words
        beganEnds?.cancel()
        beganEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.startedFor ?? 0))
            guard let self, !Task.isCancelled else { return }
            began = nil
            look()
        }
        look()
    }
}
