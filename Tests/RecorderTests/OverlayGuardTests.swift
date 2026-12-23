@testable import Agents
@testable import Capture
import AVFoundation
@testable import Document
@testable import Editing
@testable import Jobs
@testable import Recorder
@testable import Render
import XCTest

/// What went wrong on 2026-12-16, each with a test that fails if it can happen again. The list is in docs/features/editing/overlays.md.
final class OverlayGuardTests: XCTestCase {
    private let fm = FileManager.default
    private var takesIn = true
    private var root: URL!, movie: URL!, job: JobStore.Found!, notes: URL!

    override func setUp() async throws {
        root = fm.temporaryDirectory.appendingPathComponent("guards-" + UUID().uuidString).resolvingSymlinksInPath()
        notes = root.appendingPathComponent("notes")
        let project = root.appendingPathComponent("Course.ftc")
        try Package.create(project)
        movie = project.appendingPathComponent("media/REC_1.mov")
        // 4:3, like a Mac camera. The frame the person picks is another shape.
        let grey = LayerRenderTests.buffer(CGSize(width: 960, height: 720)) { _, _ in (120, 130, 140, 255) }
        try await LayerRenderTests.movie(movie, size: CGSize(width: 960, height: 720), codec: .hevc, seconds: 6) { _ in grey }
        let name = "REC_1", files = TakeFiles(movie: movie, wav: movie.deletingPathExtension().appendingPathExtension("WAV"), folder: movie.deletingLastPathComponent(), baseName: name)
        _ = try TakeFileWriter(files).save(Take(startedAt: Date(), duration: 6, video: .init(file: name + ".mov", width: 960, height: 720, fps: 30, codec: "hevc", droppedFrames: 0),
                                                audio: .init(file: name + ".WAV", device: "Mic", sampleRate: 48000), camera: "Cam", segments: [.init(start: 0, end: 6, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: []))
    }

    override func tearDown() { try? fm.removeItem(at: root) }

    private func note(_ text: String, _ start: Double, _ end: Double?, tag: Note.Tag? = nil) -> Note {
        var n = Note(text, start: start, end: end, x: 0.05, y: 0.05)
        n.tag = tag
        return n
    }

    private func make(_ t: Timeline) throws {
        try Edit(timeline: t).save(for: movie)
        let brief = OverlayBrief(t, take: movie, length: 6)
        var j = Job(sentence: brief.sentence, inputs: [.init(kind: .take, id: "Course/REC_1", path: movie.path)])
        j.overlays = brief.overlays
        job = try JobStore(root: root).make(j, in: root.appendingPathComponent("Course.ftc"))
        try JobStore.change(job.folder) { $0.state = .working }
        try fm.createDirectory(at: job.folder.appendingPathComponent("assets"), withIntermediateDirectories: true)
    }

    private func png(_ name: String, _ w: Int, _ h: Int) throws {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: job.folder.appendingPathComponent("assets/" + name))
    }

    private var now: Job { JobStore.read(job.folder)!.job }

    private func call(_ name: String, _ given: [String: Any], posts: PostCamera? = nil) async throws -> (text: String, wrong: Bool, pictures: [Data]) {
        let store = JobStore(root: root), folder = job.folder, root = root!
        let s = AgentServer(library: { AgentLibrary(root: root) }, folder: notes, mayCut: { true }, patience: 0.2, desk: { JobDesk(store: store, mine: folder, isOn: { true }) }, onlyTakes: ["Course/REC_1"], posts: posts, opened: { try await EditorModel.laidOut($0) })
        let line = String(decoding: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": name, "arguments": given.merging(["take": "Course/REC_1"]) { $1 }]]), as: UTF8.self)
        let said = await s.answer(line)
        // What the open app does with a note that was left for it.
        for (url, n) in takesIn ? AgentNote.waiting(in: notes) : [] {
            var e = try Edit.load(for: movie), t = e.timeline ?? Timeline()
            _ = n?.put(in: &t, length: 6, cut: true)
            e.timeline = t
            try e.save(for: movie)
            try fm.removeItem(at: url)
        }
        let result = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(XCTUnwrap(said).utf8)) as? [String: Any])?["result"] as? [String: Any]), parts = result["content"] as? [[String: Any]] ?? []
        return (parts.compactMap { $0["text"] as? String }.joined(separator: "\n"), result["isError"] as? Bool ?? false, parts.compactMap { ($0["data"] as? String).flatMap { Data(base64Encoded: $0) } })
    }

    private var timeline: Timeline { get throws { try XCTUnwrap(Edit.load(for: movie).timeline) } }

    // MARK: 1 and 8. Nothing goes quiet, and the page says what was made

    func testNoSilentFallback() {
        XCTAssertEqual(AppModel.overlayStep(wait: nil, noClaude: true), .noClaude)
        XCTAssertEqual(AppModel.overlayStep(wait: nil, noClaude: true, ownOnly: true), .check, "the app makes transitions without Claude")
    }

    func testAJobThatLaidThingsNeverSaysNoVideoWasMade() {
        var j = Job(sentence: "x")
        j.state = .toReview
        j.overlays = .init(notes: [.init(id: "a", text: "a")], whole: false)
        XCTAssertEqual(JobRow.now(j), "Nothing was laid on your take. Open it to see why")
        j.overlays?.laid = ["t": ["1", "2", "3", "4"]]
        XCTAssertEqual(JobRow.now(j), "4 overlays laid on your take")
        for n in [0, 4] { for s in [Job.State.toReview, .working] {
            j.state = s
            XCTAssertFalse(JobRow.empty(j, laid: n).lowercased().contains("video was made"))
        } }
    }

    /// The very job of that evening: from before the app kept count, so nothing in it says that it laid anything.
    @MainActor func testAnOldJobShowsTheTakeToo() async throws {
        var t = Timeline()
        t.notes = [note("Like a bar door", 0, 4)]
        try make(t)
        try JobStore.change(job.folder) { $0.overlays = nil; $0.state = .toReview; $0.inputs[0].title = "Return in motion." }
        let id = job.id
        XCTAssertTrue(now.isOnTake)
        // Nothing of it there any more.
        XCTAssertEqual(JobRow.empty(now, laid: 0), "Its overlays aren't on the take any more")
        XCTAssertNil(JobStore(root: root).laid(now))
        t.notes = nil
        var words = Layer(.caption, start: 1, end: 3, by: id)
        words.box = .init(x: 0.1, y: 0.7, width: 0.8, height: 0.2)
        words.words = "Hello"
        var door = Layer(.transition, start: 0, end: 2, by: id)
        door.transition = .barDoor
        var other = words
        (other.id, other.by) = ("theirs", "you")
        t.layers = [words, other, door]
        var e = try Edit.load(for: movie)
        (e.timeline, e.title) = (t, nil)
        try e.save(for: movie)
        let laid = try XCTUnwrap(JobStore(root: root).laid(now))
        XCTAssertEqual(laid.words, "1 transition, 1 caption")
        XCTAssertEqual(laid.face?.kind, .caption, "The door covers all of it, so it says less")
        XCTAssertEqual(JobRow.title(now, laid), "Overlays on Return in motion")
        XCTAssertEqual(JobRow.now(now, laid), "1 transition, 1 caption on your take")
        XCTAssertEqual(JobStore(root: root).laid(now, had: laid), laid)
        // The list has a frame of the finished video.
        let look = JobLook()
        look.isPaused = true
        look.take([id: laid])
        look.want(id)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(look.pictures[id], "Not while recording")
        look.isPaused = false
        for _ in 0..<200 where look.pictures[id] == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(look.pictures[id])
        look.take([:])
        XCTAssertNil(look.pictures[id])
        // Its page plays it.
        let page = JobPage(try XCTUnwrap(JobStore.read(job.folder)))
        await page.read(page.found)
        await page.showing?.value
        XCTAssertTrue(page.playsTake)
        XCTAssertEqual(page.onTake?.words, "1 transition, 1 caption")
    }

    /// Saying what to change goes to the layers. Claude isn't told to make a video.
    func testAChangeIsMadeOnTheTake() throws {
        var t = Timeline()
        t.notes = [note("A bar door", 0, 4)]
        try make(t)
        try JobStore.change(job.folder) { $0.overlays = nil; $0.state = .toReview; $0.session = "s" }
        let engine = JobEngine(store: JobStore(root: root), setup: .init(isOn: { true }, claude: { URL(fileURLWithPath: "/usr/bin/false") }, tools: { _, _ in { _ in nil } }))
        try engine.change(job.id, "Make the door slower")
        engine.quit()
        XCTAssertNotNil(now.overlays, "Held to looking from now on")
        XCTAssertEqual(now.overlays?.whole, true)
        XCTAssertEqual(now.changes.map(\.text), ["Make the door slower"])
        var asked = now
        asked.next = .init(.change, "Make the door slower")
        let said = JobPrompt.text(asked, folder: job.folder, lessons: [], ports: [])
        for s in ["Make the door slower", "get_layers", "check_layers", "Don't make a video"] { XCTAssertTrue(said.contains(s), s) }
        XCTAssertFalse(said.contains("new version"))
        // One that made a video still makes another.
        asked.results = [.init(version: 1, path: "exports/x")]
        XCTAssertTrue(JobPrompt.text(asked, folder: job.folder, lessons: [], ports: []).contains("Make a new version"))
    }

    @MainActor func testThePageShowsTheTakeWithThem() async throws {
        var t = Timeline()
        let n = note("A red card", 1, 3)
        t.notes = [n]
        try make(t)
        try png("red.png", 1200, 1200)
        _ = try await call("set_layers", ["layers": [["kind": "picture", "start": 1, "end": 3, "asset": ["file": "red.png"], "box": ["x": 0.3, "y": 0.3, "width": 0.3, "height": 0.3], "note": n.id.uuidString]]])
        try JobStore.change(job.folder) { $0.state = .toReview }
        let page = JobPage(try XCTUnwrap(JobStore.read(job.folder)))
        await page.read(try XCTUnwrap(JobStore.read(job.folder)))
        await page.showing?.value
        XCTAssertEqual(page.laid, 1)
        XCTAssertTrue(page.playsTake)
        XCTAssertNil(page.video)
        XCTAssertEqual(page.length ?? 0, 6, accuracy: 0.1)
        XCTAssertNotNil(page.player.currentItem?.videoComposition, "with the layers drawn")
        XCTAssertEqual(page.player.rate, 0)
    }

    // MARK: 3, 5 and the notes

    func testATransitionNoteIsTheAppsOwnAndIsExactlyAsLongAsTheNote() throws {
        var t = Timeline()
        let door = note("This could be like a black bar, door, bar, door transition.", 0, 5.07, tag: .transition), logo = note("Logo here", 3, 4)
        t.notes = [door, logo]
        let brief = OverlayBrief(t, take: movie, length: 6)
        XCTAssertEqual(brief.own.map(\.id), [door.id])
        XCTAssertEqual(brief.sent.map(\.id), [logo.id])
        XCTAssertFalse(brief.sentence.contains("black bar"), "Claude isn't asked to make it")
        let l = try XCTUnwrap(door.transitionLayer(in: 6))
        XCTAssertEqual([l.start, l.end], [0, 5.07])
        XCTAssertEqual(l.transition, .barDoor)
        t.addLayers([l])
        XCTAssertEqual(t.notes?.map(\.id), [logo.id], "a note that is done leaves the picture")
        XCTAssertEqual(t.layers?.first?.answered, door)
        XCTAssertEqual(note("fade it in", 1, nil, tag: .transition).transitionLayer(in: 6).map { [$0.start, $0.end] }, [1, 3], "without an end it is short")
        XCTAssertEqual(note("fade it in", 1, nil, tag: .transition).look, .fade)
    }

    func testNothingUnaskedGoesOnTheVideo() async throws {
        var t = Timeline()
        let n = note("A red card", 1, 3)
        t.notes = [n]
        try make(t)
        try png("red.png", 1200, 1200)
        let card: [String: Any] = ["kind": "picture", "start": 1, "end": 3, "asset": ["file": "red.png"], "box": ["x": 0.3, "y": 0.3, "width": 0.3, "height": 0.3]]
        let no = try await call("set_layers", ["layers": [card]])
        XCTAssertTrue(no.wrong)
        XCTAssertTrue(no.text.contains("for no note"), no.text)
        let other = try await call("set_layers", ["layers": [card.merging(["note": UUID().uuidString]) { $1 }]])
        XCTAssertTrue(other.wrong)
        XCTAssertNil(try timeline.layers)
        // With a wish for the whole video there can be more.
        try JobStore.change(job.folder) { $0.overlays?.whole = true }
        let yes = try await call("set_layers", ["layers": [card]])
        XCTAssertFalse(yes.wrong, yes.text)
    }

    /// 2, 3, 4: it can't say it is done before it looked, nor leave a note open without a word.
    func testAJobCantFinishWithoutLooking() async throws {
        var t = Timeline()
        let a = note("A red card", 1, 3), b = note("Shake the picture", 4, 5)
        t.notes = [a, b]
        try make(t)
        try png("red.png", 1200, 1200)
        func finish(_ could: String? = nil) async throws -> (text: String, wrong: Bool, pictures: [Data]) { try await call("finish_job", ["summary": "Done", "kind": "overlays"].merging(could.map { ["could_not": $0] } ?? [:]) { $1 }) }
        let nothing = try await finish()
        XCTAssertTrue(nothing.wrong)
        XCTAssertTrue(nothing.text.contains("A red card") && nothing.text.contains("Shake the picture"))

        _ = try await call("set_layers", ["layers": [["kind": "picture", "start": 1, "end": 3, "asset": ["file": "red.png"], "box": ["x": 0.3, "y": 0.3, "width": 0.3, "height": 0.3], "note": a.id.uuidString]]])
        XCTAssertEqual(try timeline.notes?.map(\.id), [b.id], "the note that was done is gone from the picture")
        let early = try await finish("I couldn't shake it")
        XCTAssertTrue(early.wrong, "also when it says what it couldn't do")
        XCTAssertTrue(early.text.contains("check_layers"))
        XCTAssertNotNil(JobDesk.unfinished(now, said: false), "nor by just ending its turn")

        let look = try await call("check_layers", [:])
        XCTAssertFalse(look.wrong, look.text)
        XCTAssertEqual(look.pictures.count, 1, "the real frames come with the answer, so it can't skip them")
        XCTAssertTrue(look.text.contains("A red card"), "beside the words of the note")
        let half = try await finish()
        XCTAssertTrue(half.wrong)
        XCTAssertFalse(half.text.contains("A red card"))
        XCTAssertTrue(half.text.contains("Shake the picture"))
        let done = try await finish("I can't shake the picture")
        XCTAssertFalse(done.wrong, done.text)
        let summary = try String(contentsOf: job.summary, encoding: .utf8)
        XCTAssertTrue(summary.contains("I can't shake the picture") && summary.contains("Still on your take, not done:") && summary.contains("Shake the picture"))

        // Anything laid after that has to be looked at again.
        _ = try await call("set_layers", ["layers": [["kind": "zoom", "start": 1, "end": 2, "note": a.id.uuidString]]])
        XCTAssertNotNil(JobDesk.unfinished(now, said: true))
    }

    /// The app takes nothing in while it records. That isn't the same as deleted.
    func testLayersThatArentThereYetAreNotCalledLookedAt() async throws {
        var t = Timeline()
        let a = note("Zoom in", 1, 3)
        t.notes = [a]
        try make(t)
        takesIn = false
        _ = try await call("set_layers", ["layers": [["kind": "zoom", "start": 1, "end": 2, "note": a.id.uuidString]]])
        let early = try await call("check_layers", [:])
        XCTAssertTrue(early.wrong)
        XCTAssertTrue(early.text.contains("yet"), early.text)
        XCTAssertEqual(now.overlays?.unseen.values.joined().count, 1)
        let no = try await call("finish_job", ["summary": "Done", "kind": "overlays"])
        XCTAssertTrue(no.wrong)
        takesIn = true
        let look = try await call("check_layers", [:])
        XCTAssertTrue(look.wrong, "it lands after this call")
        let again = try await call("check_layers", [:])
        XCTAssertEqual(again.pictures.count, 1, again.text)
        XCTAssertNil(JobDesk.unfinished(now, said: false))
    }

    func testAMovedTakeKeepsWhatWasLooked() {
        var o = Job.Overlays(notes: [], whole: true)
        (o.laid, o.unseen, o.problems) = (["Old/REC_1": ["a", "b"], "Old/REC_2": ["c"]], ["Old/REC_1": ["b"]], ["Old/REC_1": ["soft"]])
        o.moved("REC_1", to: "New/REC_1")
        XCTAssertEqual(o.laid, ["New/REC_1": ["a", "b"], "Old/REC_2": ["c"]])
        XCTAssertEqual([o.unseen, o.problems], [["New/REC_1": ["b"]], ["New/REC_1": ["soft"]]])
        o.moved("REC_1", to: "New/REC_1")
        XCTAssertEqual(o.count, 3)
    }

    @MainActor func testAPageThatNeverAnswersIsLetGo() async {
        let start = Date(), got: String? = await PostShot.within(0.3) { _ in }
        XCTAssertNil(got)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let late: String? = await PostShot.within(0.2) { end in end("yes"); end("twice") }
        XCTAssertEqual(late, "yes")
    }

    /// 6 and 7, as the job hears them.
    func testSoftPicturesAndOpenSidesAreFoundByTheAppItself() async throws {
        var t = Timeline()
        let a = note("A card", 1, 3), b = note("Cover it all", 4, 5), c = note("Left open", 1, 3)
        t.notes = [a, b, c]
        t.frame = .wide
        try make(t)
        try png("small.png", 200, 200)
        try png("square.png", 4000, 3000)
        _ = try await call("set_layers", ["layers": [
            ["kind": "picture", "start": 1, "end": 3, "name": "Soft", "asset": ["file": "small.png"], "box": ["x": 0, "y": 0, "width": 0.5, "height": 0.5], "note": a.id.uuidString],
            ["kind": "graphic", "start": 4, "end": 5, "name": "Open", "asset": ["file": "square.png"], "note": b.id.uuidString],
        ]])
        let look = try await call("check_layers", [:])
        XCTAssertTrue(look.text.contains("\u{201C}Soft\u{201D} is too small to be sharp"), look.text)
        XCTAssertTrue(look.text.contains("\u{201C}Open\u{201D} is meant for the whole frame") && look.text.contains("the sides stay open"), look.text)
        XCTAssertTrue(look.text.contains("\u{201C}Soft\u{201D} is under the note \u{201C}Left open\u{201D}"), look.text)
        XCTAssertTrue(try XCTUnwrap(JobDesk.leftOver(now)).contains("too small"), "the person hears it, whatever the summary says")
    }

    func testSharpness() {
        var l = Layer(.picture, start: 0, end: 1, by: "j")
        l.box = .init(x: 0, y: 0, width: 0.5, height: 1)
        let hd = CGSize(width: 1920, height: 1080), uhd = CGSize(width: 3840, height: 2160)
        func wrong(_ w: Double, _ h: Double, _ frame: CGSize, moves: Bool = false) -> Bool { LayerCheck.problem(l, file: CGSize(width: w, height: h), moves: moves, frame: frame) != nil }
        XCTAssertTrue(wrong(960, 540, hd), "as large as it shows isn't enough")
        XCTAssertFalse(wrong(1920, 1080, hd))
        XCTAssertFalse(wrong(1920, 1080, uhd), "4K doesn't ask for four times")
        XCTAssertFalse(wrong(960, 540, hd, moves: true))
        XCTAssertTrue(wrong(600, 338, hd, moves: true))
        l.box = .whole
        XCTAssertFalse(wrong(1775, 3840, CGSize(width: 1170, height: 2532)), "no more than the app opens")
    }

    // MARK: 7. The whole frame, whatever its shape

    func testATransitionCoversTheWholeFrameInEveryShape() async throws {
        for shape in [FrameShape.native, .wide, .tall] {
            for look in FilmTransition.allCases {
                var t = Timeline(), l = Layer(.transition, start: 1, end: 3)
                l.transition = look
                t.frame = shape
                t.layers = [l]
                let media = try await EditMedia.open(movie: movie, wav: nil), built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
                let maker = AVAssetImageGenerator(asset: built.asset)
                maker.videoComposition = built.video
                (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
                func points(_ s: Double) async throws -> [Double] {
                    let i = try await maker.image(at: EditMedia.time(s)).image
                    XCTAssertEqual(CGSize(width: i.width, height: i.height), media.frameSize(t))
                    let b = NSBitmapImageRep(cgImage: i), w = i.width - 1, h = i.height - 1
                    // Corners, the middle of each side, and the middle.
                    return [(0, 0), (w, 0), (0, h), (w, h), (w / 2, 0), (w / 2, h), (0, h / 2), (w, h / 2), (w / 2, h / 2)].map { b.colorAt(x: $0.0, y: $0.1)!.usingColorSpace(.sRGB)!.brightnessComponent }
                }
                let before = try await points(0.5), first = try await points(1), middle = try await points(2), after = try await points(3.2)
                let what = "\(look) in \(shape)"
                if look != .blur { XCTAssertTrue(first.allSatisfy { $0 < 0.04 }, "\(what) starts black up to every edge: \(first)") }
                XCTAssertEqual(before, after, "\(what) leaves nothing behind")
                if look == .barDoor {
                    XCTAssertTrue(middle[0...5].allSatisfy { $0 < 0.04 }, "\(what): the panels are still there, full width: \(middle)")
                    XCTAssertTrue(middle[6...8].allSatisfy { $0 > 0.3 }, "\(what): and open in the middle, side to side: \(middle)")
                }
            }
        }
    }

    func testATransitionIsOverEverythingAndOpensAlsoWhenPartOfItWasCut() async throws {
        var t = Timeline(), l = Layer(.transition, start: 1, end: 3)
        l.transition = .fade
        t.layers = [l]
        t.cuts = [.init(start: 2, end: 2.8, why: "Mine")]
        let media = try await EditMedia.open(movie: movie, wav: nil), out = AVMutableComposition()
        let laid = try media.layLayers(t, pieces: media.pieces(t), in: out, size: media.frameSize(t))
        let last = try XCTUnwrap(laid.draws.last)
        XCTAssertEqual(last.total, 1.2, accuracy: 0.01)
        XCTAssertEqual((last.end - last.start + last.played) / last.total, 1, accuracy: 0.01, "fully open at its end")
        XCTAssertGreaterThan(l.depth, Layer(.caption, start: 0, end: 1).depth)
    }

    // MARK: 4 and 5. Real posts

    func testOnlyRealPostsAndOnlyPagesThatWereFound() async throws {
        XCTAssertEqual(try PostLink("https://x.com/garyvee/status/1122512258578493440?s=20"), .x("1122512258578493440"))
        XCTAssertEqual(try PostLink("https://mobile.twitter.com/a/status/1122512258578493440/photo/1"), .x("1122512258578493440"))
        XCTAssertEqual(try PostLink("https://www.tiktok.com/@ahormozi/video/7331284256800492842"), .tiktok("7331284256800492842"))
        XCTAssertEqual(try PostLink("https://www.linkedin.com/posts/garyvaynerchuk_business-activity-6922152120645263360-abcd"), .linkedin("activity:6922152120645263360"))
        XCTAssertFalse(try PostLink("https://x.com/a/status/1122512258578493440?secret=abc").address.absoluteString.contains("secret"))
        for bad in ["http://localhost/x", "http://127.0.0.1/", "http://192.168.1.1/", "http://2130706433/", "http://0x7f.1/", "http://[::1]/", "http://printer.local/", "file:///etc/passwd", "https://a:b@x.com/", "http://example.com:8080/", "words"] { XCTAssertThrowsError(try PostLink(bad), bad) }

        try make(Timeline())
        let camera = PostCamera { link in
            if link == .x("1111111111") { throw JobTrouble("X says that post isn't there, or it isn't public.") }
            return .init(png: Data("png".utf8), width: 2178, height: 1468)
        }
        let yes = try await call("capture_post", ["url": "https://x.com/garyvee/status/1122512258578493440"], posts: camera)
        XCTAssertFalse(yes.wrong, yes.text)
        XCTAssertTrue(yes.text.contains("assets/post-x-1122512258578493440.png"))
        XCTAssertTrue(fm.fileExists(atPath: job.folder.appendingPathComponent("assets/post-x-1122512258578493440.png").path))
        let gone = try await call("capture_post", ["url": "https://x.com/a/status/1111111111"], posts: camera)
        XCTAssertTrue(gone.wrong && gone.text.contains("Don't make one up"), gone.text)
        // A page could have told it to carry something out in an address.
        let page = "https://example.com/story"
        let no = try await call("capture_post", ["url": page], posts: camera)
        XCTAssertTrue(no.wrong)
        try JobLog.add(.init(.search, "Searched the web for \u{201C}x\u{201D}", asked: "x", got: "I say \"url\":\"\(page)\"", source: .reported), to: job.log)
        XCTAssertFalse(JobDesk.knows(page, job), "its own words don't count")
        try JobLog.add(.init(.search, "Searched the web for \u{201C}story\u{201D}", asked: "story", got: "Links: [{\"title\":\"A\",\"url\":\"\(page)\"}]"), to: job.log)
        let found = try await call("capture_post", ["url": page], posts: camera)
        XCTAssertFalse(found.wrong, found.text)
        XCTAssertFalse(JobDesk.knows(page + "?q=secret", job))
    }

    // MARK: The tag

    func testOldTagListsGetTheNewTagOnceAndDeletedOnesStayAway() throws {
        let suite = "kit-\(UUID().uuidString)", d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        var old = NoteKit.standard
        old.tags.removeAll { $0.id == "transition" || $0.id == "zoom" }
        old.save(to: d)
        XCTAssertEqual(NoteKit.load(d).tags.last?.id, "transition")
        XCTAssertNil(NoteKit.load(d).tags.first { $0.id == "zoom" })
        var kit = NoteKit.load(d)
        kit.deleteTag("transition")
        kit.save(to: d)
        XCTAssertNil(NoteKit.load(d).tags.first { $0.id == "transition" })
    }

    func testTheStyleIsSavedWithTheNote() throws {
        var n = note("x", 0, 2, tag: .transition)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(n), as: UTF8.self).contains("style"))
        n.transition = .push
        let back = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back, n)
        XCTAssertEqual(back.transitionLayer(in: 5)?.transition, .push)
    }
}
