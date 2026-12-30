import AppKit
import Capture
import Foundation

// What nobody chose: a camera or mic that is unplugged, a Mac that sleeps, a disk that fills up. The recording goes on whenever it can.
// When it can't, what there is is saved, and going on is one press away.

/// What to do when the Mac wakes after a take was saved because it went to sleep.
struct AfterSleep: Equatable {
    enum Next: Equatable { case wait, goOn, ask }

    /// Longer than this away, nobody expects the camera to roll as they open the lid.
    static let longest = 30 * 60.0
    /// The camera and mic can take some seconds to be there again.
    static let patience = 20.0

    let at: Date
    let camera: DeviceInfo?, mic: DeviceInfo?
    /// It was paused, so nothing was being recorded.
    let paused: Bool
    /// In a room the call has to come back first.
    let inRoom: Bool

    /// `ready`: the take is saved and can be continued. `waited`: seconds since the Mac woke.
    func next(now: Date, waited: Double, ready: Bool, locked: Bool, cameras: [DeviceInfo], mics: [DeviceInfo]) -> Next {
        // Behind the lock screen nobody could answer, or see that it records.
        guard ready, !locked else { return .wait }
        guard !paused, !inRoom, now.timeIntervalSince(at) < Self.longest else { return .ask }
        func there(_ one: DeviceInfo?, _ all: [DeviceInfo]) -> Bool { one.map { one in all.contains { $0.id == one.id } } ?? false }
        if there(camera, cameras), there(mic, mics) { return .goOn }
        return waited < Self.patience ? .wait : .ask
    }
}

extension AppModel {
    // MARK: Devices

    /// The engine lost a device of the take, or has it back. The take never stopped.
    func devicesOfTake(_ missing: String?, _ back: String?) {
        deviceNotice = missing
        guard let words = missing ?? back else { return }
        if missing == nil { show(words) }
        sayAnywhere(words, trouble: missing != nil)
    }

    /// Also by the pill, and with the window hidden it comes back, so it is never missed.
    func sayAnywhere(_ words: String, trouble: Bool) {
        if present.isOn { present.say(trouble ? .cant(words) : .done(words)) } else if trouble { showWindow(front: false) }
    }

    // MARK: The disk

    /// How many minutes fit until the take has to be saved, from how fast its file grows. nil: not known yet.
    nonisolated static func minutesLeft(free: Int64?, size: Int64?, seconds: Double) -> Int? {
        guard let free, let size, size > 0, seconds >= 20 else { return nil }
        return max(0, Int(Double(free - stopBytes) / (Double(size) / seconds) / 60))
    }

    /// Warns from here.
    nonisolated static let warnMinutes = 15

    nonisolated static func diskWords(_ minutes: Int?) -> String {
        guard let minutes, minutes <= warnMinutes else { return "Less than 10 GB free. A recording is saved and stopped at 2 GB." }
        let left = minutes < 1 ? "Less than a minute" : "About \(minutes) \(minutes == 1 ? "minute" : "minutes")"
        return "The disk is almost full. \(left) of recording left, then it is saved and stopped. Free some space now, and it goes on."
    }

    // MARK: Sleep

    /// What was recording when the lid closed.
    func noteSleep() {
        func info(_ id: String?, _ all: [DeviceInfo]) -> DeviceInfo? { all.first { $0.id == id } }
        slept = AfterSleep(at: Date(), camera: info(cameraID, cameras), mic: info(micID, mics), paused: state == .paused, inRoom: inRoom)
    }

    /// The Mac is awake again. The take is saved by now, or is in a moment.
    func wokeUp() {
        guard slept != nil, waking == nil else { return }
        waking = Task { [weak self] in
            let began = Date()
            defer { self?.waking = nil }
            while !Task.isCancelled {
                guard let self, let slept = self.slept else { return }
                // Something else was started, or the room was left: no question about what is over.
                guard !self.isTaking, self.over == nil || self.placing, !self.warming else { self.slept = nil; return }
                let ready = slept.inRoom ? self.state == .idle && !self.hasTake && !self.placing : self.canRecoverTake
                switch slept.next(now: Date(), waited: Date().timeIntervalSince(began), ready: ready, locked: Self.isLocked, cameras: self.cameras, mics: self.mics) {
                case .wait: break
                case .goOn: self.slept = nil; return self.goOnAfterSleep(slept)
                case .ask: self.slept = nil; return self.askAfterSleep(slept)
                }
                // Hours can go by at the lock screen. A take that never got ready is not waited for.
                if Date().timeIntervalSince(began) > 60, !Self.isLocked { self.slept = nil; return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func goOnAfterSleep(_ slept: AfterSleep) {
        showWindow(front: false)
        // In a room it is a new recording there: everybody's own file begins again, so nobody is out of step.
        if slept.inRoom { if inRoom, !isTaking { present.isOn ? present.record() : recordNew() } } else { recoverTake(continueRecording: true) }
        say("Your Mac slept. The recording goes on.")
    }

    private func askAfterSleep(_ slept: AfterSleep) {
        showWindow()
        let room = slept.inRoom && inRoom
        choose("Go on recording?", "Your Mac slept, so the recording was stopped there and saved." + (room ? " It goes on as the next recording in this room." : " It goes on in the same take."),
               ["Continue Recording", "Not Now"]) { [weak self] in if $0 == 0 { self?.goOnAfterSleep(slept) } }
    }

    private static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
