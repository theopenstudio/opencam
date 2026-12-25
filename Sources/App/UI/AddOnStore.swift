import Document
import Foundation
import Render
import Transcription

/// The add-ons on this Mac, as the window shows them: what is here, what is being added and what went wrong.
@MainActor
final class AddOnStore: ObservableObject {
    /// Tests put one with stand-ins here.
    static var shared = AddOnStore()
    /// One was added or removed.
    static let changed = Notification.Name("addOnsChanged")

    let list: [AddOn]
    /// How far each one being added is, from 0 to 1.
    @Published private(set) var adding: [AddOn.ID: Double] = [:]
    @Published private(set) var problems: [AddOn.ID: String] = [:]
    /// Clear voice was in use here, and this Mac doesn't have it any more.
    @Published private(set) var lostClearVoice = false
    private var work: [AddOn.ID: Task<Bool, Never>] = [:]
    private let fetch: AddOns.Fetch?
    private let settings: UserDefaults

    /// Guest calls on or off, once somebody chose.
    static let callsKey = "guestCallsOn"
    /// A call is on, or still gets what a guest recorded.
    static var callIsOn: () -> Bool = { false }

    /// For tests: another list, another way to get the files, and settings of their own.
    init(_ list: [AddOn] = AddOn.all, fetch: AddOns.Fetch? = nil, settings: UserDefaults = .standard) {
        (self.list, self.fetch, self.settings) = (list, fetch, settings)
    }

    func isHere(_ id: AddOn.ID) -> Bool {
        switch id {
        case .transcripts: Bark.isHere
        case .clearVoice: AddOns.isHere(.clearVoice)
        // Off only where OpenCam was new. Whoever had it before keeps calls, set up or not.
        case .calls: settings.object(forKey: Self.callsKey) as? Bool ?? !FirstOpen.wasNew(settings)
        }
    }

    private func addOn(_ id: AddOn.ID) -> AddOn { list.first { $0.id == id } ?? .with(id) }

    /// Downloads it, checks it and puts it in place. One that is being added already is not added twice. True: it is here.
    @discardableResult func add(_ id: AddOn.ID) -> Task<Bool, Never> {
        if let running = work[id] { return running }
        if id == .calls {
            problems[id] = nil
            settings.set(true, forKey: Self.callsKey)
            tellAll(id)
            return Task { true }
        }
        let addOn = addOn(id), fetch = fetch ?? (id == .transcripts ? Bark.fetch : AddOns.download)
        problems[id] = nil
        adding[id] = 0
        let task = Task { () -> Bool in
            var added = false
            do {
                try await AddOns.add(addOn, fetch: fetch) { done in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.far(id, done) } }
                }
                added = true
            } catch {
                // Cancelled: nothing to say.
                if !Task.isCancelled { problems[id] = error.localizedDescription }
            }
            adding[id] = nil
            work[id] = nil
            if added { tellAll(id) }
            return added
        }
        work[id] = task
        return task
    }

    private func far(_ id: AddOn.ID, _ done: Double) {
        // Every hundredth: more often only makes the window work.
        guard let was = adding[id], done - was >= 0.01 || (done >= 1 && was < 1) else { return }
        adding[id] = done
    }

    func cancel(_ id: AddOn.ID) { work[id]?.cancel() }

    func remove(_ id: AddOn.ID) {
        problems[id] = nil
        do {
            if id == .calls {
                // Only the switch. The keys, the rooms and what was recorded stay.
                guard !Self.callIsOn() else { throw AddOns.Trouble("A call is still on, or still getting a guest's recording. Turn guest calls off when that's done.") }
                settings.set(false, forKey: Self.callsKey)
            } else { try AddOns.remove(addOn(id)) }
            // They took it off themselves, so nothing is lost.
            if id == .clearVoice { forgetLost() }
            tellAll(id)
        } catch { problems[id] = error.localizedDescription }
    }

    private func tellAll(_ id: AddOn.ID) {
        objectWillChange.send()
        if AddOns.isHere(.clearVoice) { lostClearVoice = false }
        NotificationCenter.default.post(name: Self.changed, object: id.rawValue)
    }

    /// As OpenCam quits. What was half downloaded goes.
    func quit() {
        for task in work.values { task.cancel() }
        AddOns.tidy(mine: true)
    }

    // MARK: After an update

    static let notLostKey = "clearVoiceNotMissed"

    /// Clear voice came with the app until 1.99.30. Where it could not be carried over, someone who used it is told once, until they add it or close it.
    func lookForLost(_ store: UserDefaults = SoundDefaults.store) {
        lostClearVoice = !VoiceClear.isHere && !store.bool(forKey: Self.notLostKey) && (store.bool(forKey: SoundDefaults.clearKey) || Self.wasUsed)
    }

    /// A voice was made with it before.
    private static var wasUsed: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: EditorModel.caches.path)) ?? []).contains { $0.contains("-clear1") }
    }

    func forgetLost(_ store: UserDefaults = SoundDefaults.store) {
        store.set(true, forKey: Self.notLostKey)
        lostClearVoice = false
    }
}
