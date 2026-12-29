@testable import Capture
import CoreMedia
import ScreenCaptureKit
import XCTest

/// Nothing on the hidden list in a picture, with a made-up macOS. No screen is captured and nothing is opened.
final class HideGateTests: XCTestCase {
    /// macOS, answering only when the test says so.
    private final class Mac {
        var allowed = true
        var apps: [HidePlan.App] = [], windows: [HidePlan.Window] = [], normal: Set<CGWindowID> = []
        var running: Set<pid_t> = [], dead: Set<pid_t> = [], onScreen: Set<pid_t> = []
        var checks = 0, asks = 0, seconds = 100.0
        var fetching: [(Result<HideContent, Error>) -> Void] = []
        var updating: [(plan: HidePlan, done: (Error?) -> Void)] = []
        private var timers: [(at: Double, body: () -> Void)] = []

        var clock: CMTime { CMTime(seconds: seconds, preferredTimescale: 1000) }
        var mac: HideMac {
            HideMac(allowed: { self.allowed }, content: { self.fetching.append($0) },
                    running: { list in list.apps.isEmpty ? [] : self.running }, app: { _ in nil }, alive: { !self.dead.contains($0) },
                    onScreen: { self.checks += 1; return !self.onScreen.isDisjoint(with: $0) },
                    now: { self.clock }, after: { self.timers.append((self.seconds + $0, $1)) })
        }
        var link: HideWatch.Link {
            .init(update: { _, plan, done in self.updating.append((plan, done)) }, ask: { self.asks += 1 })
        }

        /// Time goes by, and what was due happens, in order.
        func wait(_ delay: Double) {
            let end = seconds + delay
            while let next = timers.indices.filter({ timers[$0].at <= end }).min(by: { timers[$0].at < timers[$1].at }) {
                let timer = timers.remove(at: next)
                seconds = max(seconds, timer.at)
                timer.body()
            }
            seconds = end
        }
        func list() {
            let all = fetching
            fetching = []
            for one in all { one(.success(HideContent(apps: apps, windows: windows, normal: normal))) }
        }
        func confirm(_ error: Error? = nil) {
            let all = updating
            updating = []
            for one in all { one.done(error) }
        }
    }

    private let board = HideBoard()
    private let notes = HidePlan.App(pid: 11, id: "test.notes"), mail = HidePlan.App(pid: 12, id: "test.mail")

    /// A stream that runs, with the list applied.
    private func running(_ mac: Mac, list: HideList = HideList()) -> HideWatch {
        board.list = list
        let watch = HideWatch(mac: mac.mac, board: board, own: { false })
        watch.prepare { _ in }
        mac.list()
        watch.started(mac.link)
        return watch
    }

    /// A picture made now.
    private func shows(_ watch: HideWatch, _ mac: Mac) -> Bool { watch.gate.lets(mac.clock) }

    func testNothingPassesWhileHeld() {
        let mac = Mac()
        mac.apps = [notes]
        let watch = running(mac)
        XCTAssertTrue(shows(watch, mac))
        board.list = HideList(apps: ["test.notes"])
        // Held on the spot, before macOS is asked for anything.
        XCTAssertFalse(shows(watch, mac))
        XCTAssertFalse(watch.gate.lets(mac.clock, picture: false), "Nor its sound")
        mac.list()
        XCTAssertFalse(shows(watch, mac))
        XCTAssertEqual(mac.updating.map(\.plan.apps), [[11]])
        mac.confirm()
        mac.wait(0.01)
        XCTAssertTrue(shows(watch, mac))
    }

    func testAPictureFromBeforeTheAnswerIsDropped() {
        let mac = Mac()
        mac.apps = [notes]
        let watch = running(mac)
        board.list = HideList(apps: ["test.notes"])
        let old = mac.clock
        mac.wait(0.2)
        mac.list()
        mac.confirm()
        XCTAssertFalse(watch.gate.lets(old))
        XCTAssertTrue(shows(watch, mac))
    }

    func testTheListIsThereFromTheFirstPicture() {
        let mac = Mac()
        mac.apps = [notes, mail]
        mac.windows = [.init(id: 5, pid: 12)]
        board.list = HideList(apps: ["test.notes"], windows: [5])
        let watch = HideWatch(mac: mac.mac, board: board, own: { false })
        var first: HidePlan?
        watch.prepare { first = try? $0.get().1 }
        mac.list()
        XCTAssertEqual(first, HidePlan(apps: [11], exceptions: [5]))
        // Changed before the stream was there: nothing until it has the new one.
        board.list = HideList(apps: ["test.notes", "test.mail"])
        XCTAssertFalse(shows(watch, mac))
        watch.started(mac.link)
        mac.list()
        XCTAssertEqual(mac.updating.map(\.plan.apps), [[11, 12]])
        XCTAssertFalse(shows(watch, mac))
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
    }

    /// Running, not in macOS's list, and showing a window when the sharing starts.
    func testAnAppMacOSDoesNotListIsNeverShown() {
        let mac = Mac()
        (mac.running, mac.onScreen) = ([11], [11])
        let watch = running(mac, list: HideList(apps: ["test.notes"]))
        XCTAssertFalse(shows(watch, mac))
    }

    func testAnOpenedAppHoldsOnlyOnceItHasAWindow() {
        let mac = Mac()
        let watch = running(mac, list: HideList(apps: ["test.notes"]))
        mac.running = [11]
        board.opened(11, app: "test.notes")
        mac.list()
        XCTAssertTrue(shows(watch, mac), "No window yet")
        XCTAssertTrue(mac.updating.isEmpty)
        mac.onScreen = [11]
        XCTAssertFalse(shows(watch, mac))
        // macOS still does not offer it: asked again and again, and nothing shows.
        for _ in 0..<4 {
            mac.wait(0.11)
            mac.list()
            XCTAssertFalse(shows(watch, mac))
        }
        mac.apps = [notes]
        mac.wait(0.11)
        mac.list()
        XCTAssertFalse(shows(watch, mac))
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
        XCTAssertTrue(watch.gate.waitsFor.isEmpty)
    }

    func testAnAppThatQuitsDoesNotHoldForEver() {
        let mac = Mac()
        let watch = running(mac, list: HideList(apps: ["test.notes"]))
        (mac.running, mac.onScreen) = ([11], [11])
        board.opened(11, app: "test.notes")
        mac.list()
        XCTAssertFalse(shows(watch, mac))
        (mac.running, mac.onScreen, mac.dead) = ([], [], [11])
        mac.wait(1.1)
        mac.list()
        mac.wait(0.01)
        XCTAssertTrue(shows(watch, mac))
        // Opened again, with another process: the same once more.
        (mac.running, mac.onScreen) = ([13], [13])
        board.opened(13, app: "test.notes")
        XCTAssertFalse(shows(watch, mac))
        mac.apps = [.init(pid: 13, id: "test.notes")]
        mac.wait(0.11)
        mac.list()
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
    }

    func testNoWindowCheckWithNothingExpected() {
        let mac = Mac()
        mac.apps = [notes]
        mac.running = [11]
        let watch = running(mac, list: HideList(apps: ["test.notes"]))
        for _ in 0..<30 { XCTAssertTrue(shows(watch, mac)) }
        XCTAssertEqual(mac.checks, 0)
    }

    func testOnlyTheNewestChangeCounts() {
        let mac = Mac()
        mac.apps = [notes, mail]
        let watch = running(mac)
        board.list = HideList(apps: ["test.notes"])
        mac.list()
        // Shown and hidden something else before macOS answered.
        board.list = HideList()
        board.list = HideList(apps: ["test.mail"])
        XCTAssertEqual(mac.updating.count, 1, "One change at a time, so macOS ends with the newest")
        mac.confirm()
        XCTAssertFalse(shows(watch, mac), "The answer to an older change")
        mac.list()
        XCTAssertEqual(mac.updating.map(\.plan.apps), [[12]])
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
    }

    func testAFailureKeepsHoldingAndTriesAgain() {
        struct No: Error {}
        let mac = Mac()
        mac.apps = [notes]
        let watch = running(mac)
        var problems: [String] = [], applies: [Bool] = []
        watch.onProblem = { problems.append($0) }
        watch.onChange = { applies.append(watch.applies) }
        board.list = HideList(apps: ["test.notes"])
        for _ in 0..<3 {
            mac.list()
            mac.confirm(No())
            XCTAssertFalse(shows(watch, mac))
            mac.wait(1.01)
        }
        XCTAssertEqual(problems, [HideWatch.failed], "Said once")
        mac.list()
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
        XCTAssertEqual(applies, [false, true])
    }

    func testAStillScreenIsAskedForANewPicture() {
        let mac = Mac()
        mac.windows = [.init(id: 5, pid: 12)]
        let watch = running(mac)
        board.list = HideList(windows: [5])
        mac.list()
        XCTAssertEqual(mac.updating.map(\.plan.exceptions), [[5]])
        mac.confirm()
        mac.wait(0.51)
        XCTAssertEqual(mac.asks, 1)
        mac.wait(0.1)
        XCTAssertTrue(shows(watch, mac))
        mac.wait(2)
        XCTAssertEqual(mac.asks, 1, "One came")
        // One that came by itself is enough.
        board.list = HideList()
        mac.list()
        mac.confirm()
        XCTAssertTrue(shows(watch, mac))
        mac.wait(2)
        XCTAssertEqual(mac.asks, 1)
    }

    func testAStillScreenIsAskedUntilAPictureComes() {
        let mac = Mac()
        mac.windows = [.init(id: 5, pid: 12)]
        let watch = running(mac)
        board.list = HideList(windows: [5])
        mac.list()
        mac.confirm()
        for _ in 0..<12 { mac.wait(1) }
        XCTAssertGreaterThan(mac.asks, 5, "It never gives up, as the held picture shows what was hidden")
        let asked = mac.asks
        XCTAssertTrue(shows(watch, mac))
        for _ in 0..<4 { mac.wait(1) }
        XCTAssertEqual(mac.asks, asked)
    }

    /// The same setup again brings no new picture of a still screen.
    func testEachAskIsAnotherSetup() {
        let a = HideWatch.nudged(SCStreamConfiguration()).minimumFrameInterval, b = HideWatch.nudged(SCStreamConfiguration()).minimumFrameInterval
        XCTAssertNotEqual(a, b)
    }

    func testStoppedWhileHeldNothingGoesOn() {
        let mac = Mac()
        mac.apps = [notes]
        let watch = running(mac)
        board.list = HideList(apps: ["test.notes"])
        mac.list()
        watch.end()
        mac.confirm(RecorderErrorForTest())
        mac.wait(5)
        board.list = HideList()
        XCTAssertTrue(mac.fetching.isEmpty)
        XCTAssertTrue(mac.updating.isEmpty)
        XCTAssertEqual(mac.asks, 0)
    }
    private struct RecorderErrorForTest: Error {}

    func testEveryMonitorGetsTheList() {
        let one = Mac(), two = Mac()
        one.apps = [notes]
        two.apps = [notes]
        let a = running(one), b = running(two)
        board.list = HideList(apps: ["test.notes"])
        XCTAssertFalse(shows(a, one))
        XCTAssertFalse(shows(b, two))
        for mac in [one, two] {
            mac.list()
            XCTAssertEqual(mac.updating.map(\.plan.apps), [[11]])
            mac.confirm()
        }
        XCTAssertTrue(shows(a, one))
        XCTAssertTrue(shows(b, two))
    }

    func testOurOwnNormalWindowsStillShowInAQuickRecording() {
        let mac = Mac(), us = ProcessInfo.processInfo.processIdentifier
        mac.apps = [.init(pid: us, id: "test.us")]
        mac.windows = [.init(id: 1, pid: us), .init(id: 2, pid: us), .init(id: 3, pid: us)]
        mac.normal = [1, 2]
        let watch = HideWatch(mac: mac.mac, board: board, own: { true }, hide: [2])
        var first: HidePlan?
        watch.prepare { first = try? $0.get().1 }
        mac.list()
        XCTAssertEqual(first, HidePlan(apps: [us], exceptions: [1]))
        // One that opens later is not let in.
        watch.started(mac.link)
        mac.normal = [1, 2, 3]
        board.list = HideList(apps: ["test.notes"])
        mac.list()
        XCTAssertEqual(mac.updating.map(\.plan.exceptions), [[1]])
    }

    func testWithoutTheSwitch() {
        let mac = Mac()
        mac.allowed = false
        let watch = HideWatch(mac: mac.mac, board: board, own: { false })
        watch.started(mac.link)
        XCTAssertFalse(watch.applies)
        // An app is added while it is shared, and the person is asked.
        var answer: ((Bool) -> Void)?, problems: [String] = []
        watch.onAsk = { { answer = $0 } }
        watch.onProblem = { problems.append($0) }
        board.list = HideList(apps: ["test.notes"])
        XCTAssertFalse(shows(watch, mac))
        answer?(false)
        XCTAssertFalse(shows(watch, mac))
        XCTAssertEqual(problems, [HideWatch.denied])
        board.list = HideList(apps: ["test.mail"])
        answer?(true)
        XCTAssertTrue(shows(watch, mac))
        // Said once is enough.
        board.list = HideList(apps: ["test.notes"])
        XCTAssertTrue(shows(watch, mac))
        XCTAssertTrue(mac.fetching.isEmpty)
    }
}
