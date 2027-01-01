import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render

/// The tour, and the words that go with it. Each test has its own defaults, so nothing is seen before it and no real setting changes.
@MainActor
final class TourTests: XCTestCase {
    private func tour() -> (TourModel, UserDefaults, () -> Void) {
        let name = "tour-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        return (TourModel(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: name) })
    }

    func testStopsLinkToRealHelp() {
        let stops = HelpCatalog.tourStops
        XCTAssertEqual(stops.map(\.id).count, Set(stops.map(\.id)).count)
        for kind in TourKind.allCases {
            let n = stops.filter { $0.tour == kind }.count
            switch kind {
            // One of them only shows with an iPhone there, and three only with people in the room.
            case .recording: XCTAssertTrue((5...19).contains(n), "\(n)")
            case .editor: XCTAssertTrue((7...17).contains(n), "\(n)")
            case .jobHistory, .storage, .meetings: XCTAssertEqual(n, 1)
            case .notes: XCTAssertTrue((4...6).contains(n), "\(n)")
            }
        }
        for stop in stops {
            XCTAssertNotNil(HelpCatalog.target(stop.learn), "\(stop.id): \(stop.learn)")
            XCTAssertFalse(stop.areas.isEmpty)
            for text in [stop.title, stop.text] {
                XCTAssertNil(text.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014};")), stop.id)
            }
            XCTAssertLessThan(stop.text.count, 260, "A card says one or two sentences: \(stop.id)")
        }
        // Every row in What you can do leads somewhere, and the first section is that list.
        XCTAssertEqual(HelpCatalog.sections[0].title, "What you can do")
        for entry in HelpCatalog.sections.flatMap(\.entries) where entry.go != nil {
            XCTAssertNotNil(HelpCatalog.target(entry.go!), "\(entry.name): \(entry.go!)")
        }
        let listed = HelpCatalog.sections[0].entries.map(\.name)
        for want in ["Recording and fixing as you go", "Screen sharing", "Import a video you filmed separately", "Notes", "Tags", "Cleaning up (Items)",
                     "Editing with the transcript", "Color and palettes", "Two cameras", "Export and Claude, AI"] {
            XCTAssertTrue(listed.contains(want), want)
        }
    }

    func testShowsOnceAndSkipIsRemembered() {
        let (a, defaults, done) = tour()
        defer { done() }
        /// Opens by itself, with these parts on screen: what it shows.
        func shows(_ t: TourModel, _ kind: TourKind, _ parts: Set<TourArea>) -> [String] {
            guard t.startIfDue(kind) else { return [] }
            t.update(shown: parts)
            return t.steps.map(\.id)
        }
        XCTAssertFalse(a.seen(.recording))
        XCTAssertEqual(shows(a, .recording, [.pickers, .picture]), ["pickers", "picture"])
        a.end()  // Skip
        XCTAssertFalse(a.isOpen)
        XCTAssertEqual(shows(a, .recording, [.pickers, .picture]), [], "Not again")
        XCTAssertFalse(a.isOpen)
        // After a restart of the app, with the same settings.
        let b = TourModel(defaults: defaults)
        XCTAssertEqual(shows(b, .recording, [.pickers, .picture]), [])
        XCTAssertFalse(b.isOpen)
        // The editor tour is its own: skipping one does not skip the other.
        XCTAssertTrue(b.startIfDue(.editor))
        b.cancel()
        XCTAssertEqual(shows(b, .editor, [.timeline, .export]), [])
        // Show Tour in the menu works any time, and does not change what was seen.
        b.start(.recording)
        XCTAssertTrue(b.isOpen)
        // Someone who updates has none of these settings, so they get it once, like a new person.
        let (fresh, _, done2) = tour()
        defer { done2() }
        XCTAssertTrue(fresh.startIfDue(.recording))
        // Notes is only ever asked for.
        XCTAssertFalse(fresh.seen(.notes))
    }

    /// Someone who saw the tour before gets only what came later, each stop once, when its part is on screen.
    func testNewStopsShowOnceToPeopleWhoSawTheTour() {
        let (old, defaults, done) = tour()
        defer { done() }
        defaults.set(true, forKey: "tour.recording.seen")
        // On Home.
        XCTAssertTrue(old.startIfDue(.recording))
        old.update(shown: [.start, .pickers, .takes])
        XCTAssertEqual(old.steps.map(\.id), ["start", "takes", "organize-takes"], "The updated take review appears once")
        XCTAssertTrue(old.onlyNew)
        old.next()
        old.next()
        old.next()
        XCTAssertFalse(old.isOpen)
        XCTAssertTrue(old.startIfDue(.recording))
        old.update(shown: [.productFeedback])
        XCTAssertEqual(old.steps.map(\.id), ["productFeedback"])
        old.end()
        // In the Studio, after a restart.
        let later = TourModel(defaults: defaults)
        XCTAssertTrue(later.startIfDue(.recording))
        later.update(shown: [.controls, .addScreen, .presenter, .room])
        XCTAssertEqual(later.steps.map(\.id), ["add-screen", "presenter", "studio-room", "finish-take"])
        later.next()
        XCTAssertEqual([later.number, later.count], [2, 4], "The ones already passed stay, so Back works")
        later.end()  // Skip
        XCTAssertTrue(later.startIfDue(.recording), "Some are left, for when an iPhone or a guest is there")
        later.update(shown: [.controls, .addScreen, .presenter, .room])
        XCTAssertFalse(later.isOpen, "Skip counts for all that were there")
        XCTAssertTrue(later.startIfDue(.recording))
        later.update(shown: [.controls, .addScreen, .jobs, .sessionHeader])
        XCTAssertEqual(later.steps.map(\.id), ["jobs", "session-close"])
        later.next()
        later.next()
        // Alone, nothing says how to move people. With a guest there it does.
        XCTAssertTrue(later.startIfDue(.recording))
        later.update(shown: [.controls, .picture, .room])
        XCTAssertFalse(later.isOpen)
        XCTAssertTrue(later.startIfDue(.recording))
        later.update(shown: [.controls, .picture, .room, .chat, .people])
        XCTAssertEqual(later.steps.map(\.id), ["chat", "room-faces", "people"])
        later.end()
        XCTAssertTrue(later.startIfDue(.recording))
        later.update(shown: [.takes, .lastTake])
        XCTAssertEqual(later.steps.map(\.id), ["last-take"])
        later.end()
        XCTAssertFalse(later.startIfDue(.recording))
        // A recording that starts in the middle is no skip.
        XCTAssertTrue(later.startIfDue(.editor))
        later.end()
        defaults.set(true, forKey: "tour.editor.seen")
        XCTAssertTrue(later.startIfDue(.editor))
        later.update(shown: [.view, .panel])
        XCTAssertEqual(later.steps.map(\.id), ["view", "keys", "live-overlays", "editor-panel-158", "overlay-review-154"])
        later.cancel()
        XCTAssertTrue(later.startIfDue(.editor))
        // A take without a View row: that stop waits for one that has it.
        later.update(shown: [.panel])
        later.next()
        XCTAssertEqual(later.current?.id, "live-overlays")
        later.next()
        XCTAssertEqual(later.current?.id, "editor-panel-158")
        later.next()
        XCTAssertEqual(later.current?.id, "overlay-review-154")
        later.next()
        XCTAssertTrue(later.startIfDue(.editor))
        later.update(shown: [.panel])
        XCTAssertFalse(later.isOpen, "Nothing new is on screen")
        XCTAssertTrue(later.hasNew(.editor))
        // Asked for, it is the whole tour.
        later.start(.editor)
        later.update(shown: [.view, .panel, .export])
        XCTAssertGreaterThan(later.count, 5)
    }

    func testNewStopsSayTheirVersion() {
        let new = HelpCatalog.tourStops.filter { $0.since != nil }
        XCTAssertEqual(new.map(\.id), ["start", "productFeedback", "add-screen", "storage-backups", "meeting-list", "job-history", "jobs", "session-close", "presenter", "studio-room", "chat", "room-faces", "people", "finish-take", "last-take", "takes", "organize-takes", "version-history", "view", "split", "keys", "live-overlays", "editor-panel-158", "overlay-review-154", "edit-stage-155"])
        for stop in new { XCTAssertNotNil(stop.since?.range(of: #"^1\.\d+$"#, options: .regularExpression), stop.id) }
    }

    func testStopsWhoseAreaIsMissingAreSkipped() {
        let (t, _, done) = tour()
        defer { done() }
        t.start(.recording)
        XCTAssertEqual(t.steps.count, 0, "Nothing until the window has said what is on screen")
        t.update(shown: [.pickers, .controls, .takes])
        XCTAssertEqual(t.steps.map(\.id), ["pickers", "record", "finish-take", "takes", "organize-takes"])
        XCTAssertEqual([t.number, t.count], [1, 5])
        t.next(); t.next(); t.next()
        XCTAssertEqual(t.current?.id, "takes")
        t.next()
        XCTAssertEqual(t.current?.id, "organize-takes")
        XCTAssertTrue(t.isLast)
        t.back()
        t.back()
        XCTAssertEqual(t.current?.id, "finish-take")
        t.back()
        XCTAssertEqual(t.current?.id, "record")
        // The takes list is hidden while it is open: that stop goes, and the tour carries on.
        t.update(shown: [.pickers, .controls])
        XCTAssertEqual(t.steps.map(\.id), ["pickers", "record", "finish-take"])
        t.next()
        XCTAssertTrue(t.isLast)
        t.next()
        XCTAssertFalse(t.isOpen, "Done")
        // Nothing on screen: nothing to show.
        t.start(.editor)
        t.update(shown: [])
        XCTAssertFalse(t.isOpen)
        // Any one of a stop's areas is enough.
        t.start(.recording)
        t.update(shown: [.recordingBar])
        XCTAssertEqual(t.current?.id, "record")
    }

    func testPanelsFollowTheStops() {
        let (t, _, done) = tour()
        defer { done() }
        var wanted: [String?] = []
        t.panelWanted = { wanted.append($0) }
        t.start(.editor)
        t.update(shown: [.panel, .export])
        XCTAssertEqual(t.steps.map(\.id), ["keys", "items", "transcript", "color", "sound", "live-overlays", "editor-panel-158", "overlay-review-154", "export"])
        t.next(); t.next()
        t.next(); t.next()
        t.next(); t.next()
        t.next(); t.next()
        t.end()
        XCTAssertEqual(wanted, ["cuts", "cuts", "transcript", "color", "sound", "overlays", "transcript", "overlays", nil, nil])
    }

    /// A take with no voice of its own shows Items in place of Sound, so the Sound stop is passed over.
    func testTheSoundStopIsSkippedWithNoVoice() {
        let (t, _, done) = tour()
        defer { done() }
        var wanted: [String?] = []
        t.panelWanted = { wanted.append($0) }
        t.skipped = { ["sound"] }
        t.start(.editor)
        t.update(shown: [.panel, .export])
        XCTAssertEqual(t.steps.map(\.id), ["keys", "items", "transcript", "color", "live-overlays", "editor-panel-158", "overlay-review-154", "export"])
        t.next(); t.next(); t.next(); t.next(); t.next()
        t.next(); t.next()
        XCTAssertEqual(t.current?.id, "export")
        XCTAssertFalse(wanted.contains("sound"))
    }

    func testKeys() {
        let (t, _, done) = tour()
        defer { done() }
        XCTAssertFalse(t.press(124), "Closed: not ours")
        t.start(.recording)
        t.update(shown: [.pickers, .picture, .controls])
        XCTAssertTrue(t.press(124))  // right
        XCTAssertEqual(t.current?.id, "picture")
        XCTAssertTrue(t.press(123))  // left
        XCTAssertEqual(t.current?.id, "pickers")
        XCTAssertTrue(t.press(36))  // return
        XCTAssertEqual(t.current?.id, "picture")
        XCTAssertTrue(t.press(76))  // enter
        XCTAssertEqual(t.current?.id, "record")
        XCTAssertFalse(t.press(15), "R is not a tour key. The app swallows it, so it never reaches Record.")
        XCTAssertTrue(t.isOpen)
        XCTAssertTrue(t.press(53))  // esc
        XCTAssertFalse(t.isOpen)
    }

    func testNeverOpensOverARecording() {
        XCTAssertTrue(TourModel.canOpen(idle: true, recordingInto: false, asked: false, placing: false, sheet: false))
        XCTAssertFalse(TourModel.canOpen(idle: false, recordingInto: false, asked: false, placing: false, sheet: false))
        XCTAssertFalse(TourModel.canOpen(idle: true, recordingInto: true, asked: false, placing: false, sheet: false))
        XCTAssertFalse(TourModel.canOpen(idle: true, recordingInto: false, asked: true, placing: false, sheet: false))
        XCTAssertFalse(TourModel.canOpen(idle: true, recordingInto: false, asked: false, placing: true, sheet: false))
        XCTAssertFalse(TourModel.canOpen(idle: true, recordingInto: false, asked: false, placing: false, sheet: true))
        // A recording that starts closes it, and the How to card does not then open by itself.
        let (t, _, done) = tour()
        defer { done() }
        var ended = false
        t.ended = { _ in ended = true }
        t.start(.recording)
        t.cancel()
        XCTAssertFalse(t.isOpen)
        XCTAssertFalse(ended)
        // Notes and the editor tour need a take. With none open nothing starts, and nothing is saved as seen.
        let model = AppModel.shared
        XCTAssertNil(model.edit)
        model.runTour(.notes)
        model.runTour(.editor)
        XCTAssertFalse(model.tour.isOpen)
        XCTAssertFalse(model.offerTour(.editor))
        XCTAssertFalse(model.tour.isOpen, "Other tests never see a tour")
    }

    func testSearch() {
        XCTAssertTrue(HelpCatalog.search("   ").isEmpty)
        XCTAssertTrue(HelpCatalog.search("scrap").contains { $0.entry.name == "Scrap" })
        XCTAssertTrue(HelpCatalog.search("cmd z").contains { $0.entry.name == "Undo" }, "By key")
        XCTAssertTrue(HelpCatalog.search("NOTE tag").contains { $0.entry.name == "Tag a note" }, "Any case, every word")
        XCTAssertTrue(HelpCatalog.search("zzzzqq").isEmpty)
        let hit = HelpCatalog.search("masking").first!
        XCTAssertEqual(HelpCatalog.target(hit.entry.name)?.section, hit.section)
        // A section is a place too.
        XCTAssertEqual(HelpCatalog.target("Items")?.section, "Items")
        XCTAssertNil(HelpCatalog.target("Items")?.entry)
    }

    func testCardGoesBesideWhatIsLit() {
        let size = CGSize(width: 300, height: 190)
        for window in [CGSize(width: 800, height: 600), CGSize(width: 1280, height: 800)] {
            let bounds = CGRect(origin: .zero, size: window)
            let lits = [CGRect(x: 10, y: 5, width: 400, height: 40),  // the top bar
                        CGRect(x: 0, y: window.height - 80, width: window.width, height: 80),  // the bottom bar
                        CGRect(x: 250, y: 60, width: window.width - 260, height: window.height - 170),  // the picture
                        CGRect(x: window.width - 300, y: 50, width: 300, height: window.height - 130),  // the panel
                        CGRect(x: 0, y: 50, width: 240, height: window.height - 140)]  // the takes
            for lit in lits {
                let at = TourPlace.card(size, lit: lit, in: bounds)
                let card = CGRect(origin: at, size: size)
                XCTAssertTrue(bounds.contains(card), "\(window) \(lit): \(card)")
                if lit.width < window.width * 0.6 || lit.height < window.height * 0.5 {
                    XCTAssertFalse(card.intersects(lit), "\(window) \(lit): \(card)")
                }
            }
        }
        XCTAssertFalse(TourPlace.valid(.zero, in: CGRect(x: 0, y: 0, width: 800, height: 600)))
        XCTAssertFalse(TourPlace.valid(CGRect(x: 900, y: 10, width: 100, height: 100), in: CGRect(x: 0, y: 0, width: 800, height: 600)))
        XCTAssertTrue(TourPlace.valid(CGRect(x: 10, y: 10, width: 100, height: 100), in: CGRect(x: 0, y: 0, width: 800, height: 600)))
    }

    // MARK: Pictures

    private func movie(_ url: URL) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let w = ScreenWriter(url: url)
        for i in 0..<180 {
            w.append(out!, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 6) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    private func shot(_ view: some View, _ size: CGSize, _ name: String, wait: Double = 0.8) async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { return }
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.12, alpha: 1)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(wait))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
    }

    /// The buttons sit inside the bar, which is a part of the tour itself. Both have to be found.
    func testAPartInsideAnotherPartIsFound() async throws {
        _ = NSApplication.shared
        let tour = TourModel(defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
        tour.start(.recording)
        let bar = HStack {
            Color.red.frame(width: 80, height: 40).tourStop(.presenter)
            Color.red.frame(width: 80, height: 40).tourStop(.room, when: false)
            Color.red.frame(width: 80, height: 40).tourStop(.addScreen)
        }.padding().tourStop(.controls)
        try await laidOut(bar.frame(width: 600, height: 400).tourLayer(tour, hidden: false) { _ in }, CGSize(width: 600, height: 400))
        XCTAssertEqual(tour.shown, [.controls, .presenter, .addScreen])
    }

    /// What was new in 1.132 has a stop on the real Studio, small and large.
    func testTheStudiosButtonsHaveTheirStops() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, was = model.room
        defer { model.tour.cancel(); model.room = was }
        model.edit = nil
        model.room = .record
        for size in [CGSize(width: 800, height: 600), CGSize(width: 1280, height: 800)] {
            model.tour.start(.recording)
            try await laidOut(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)), size)
            let ids = model.tour.steps.map(\.id)
            for id in ["add-screen", "presenter", "studio-room", "finish-take"] { XCTAssertTrue(ids.contains(id), "\(id) at \(Int(size.width)): \(ids)") }
            model.tour.cancel()
        }
    }

    private func laidOut(_ view: some View, _ size: CGSize) async throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        window.contentView = nil
    }

    /// Every stop of every tour over the whole window, at two sizes, when RECORDER_SHOTS names a folder.
    func testTourShots() async throws {
        guard ProcessInfo.processInfo.environment["RECORDER_SHOTS"] != nil else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await movie(url)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        let edit = EditorModel(await TakeLibrary.item(url))
        defer { edit.close(); try? FileManager.default.removeItem(at: dir); model.tour.cancel(); model.edit = nil }
        try await Task.sleep(for: .seconds(2))
        model.tour.panelWanted = { UserDefaults.standard.set($0 ?? "cuts", forKey: "editTab") }
        for size in [CGSize(width: 800, height: 600), CGSize(width: 1280, height: 800)] {
            for kind in TourKind.allCases where kind != .storage {
                model.edit = kind == .recording ? nil : edit
                let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                model.tour.start(kind)
                // The window says what is on screen when it is drawn, so the first picture waits for it.
                let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1))
                XCTAssertGreaterThan(model.tour.count, 3, "\(kind) \(size)")
                var n = 0
                while model.tour.isOpen, n < 16 {
                    // The card is measured first, then put in its place.
                    for _ in 0..<2 { host.layoutSubtreeIfNeeded(); host.display(); try await Task.sleep(for: .seconds(0.1)) }
                    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let name = "tour-\(kind.rawValue)-\(Int(size.width))-\(n + 1)-\(model.tour.current?.id ?? "none")"
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["RECORDER_SHOTS"]!).appendingPathComponent("\(name).png"))
                    model.tour.next()
                    n += 1
                    try await Task.sleep(for: .seconds(0.5))
                }
                model.tour.cancel()
            }
        }
        model.edit = nil
        // The How to card: the new first section, and a search.
        let name = UUID().uuidString, help = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { help.removePersistentDomain(forName: name) }
        for size in [CGSize(width: 800, height: 600), CGSize(width: 1280, height: 800)] {
            try await shot(HowToOverlay(model: model).defaultAppStorage(help).environment(\.fit, Fit.of(size)), size, "howto-what-\(Int(size.width))")
            model.helpSearch.query = "note"
            try await shot(HowToOverlay(model: model).defaultAppStorage(help).environment(\.fit, Fit.of(size)), size, "howto-search-\(Int(size.width))")
            model.helpSearch.query = ""
        }
        help.set("Notes", forKey: "helpSection")
        try await shot(HowToOverlay(model: model).defaultAppStorage(help).environment(\.fit, Fit.of(CGSize(width: 800, height: 600))), CGSize(width: 800, height: 600), "howto-notes-800")
    }
}
