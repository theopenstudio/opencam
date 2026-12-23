import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render

final class CardTests: XCTestCase {
    private let three: [CardSource] = [.me, .camera2, .screen(0)]
    private let sizes: [CardSource: CGSize] = [.me: CGSize(width: 3840, height: 2160), .camera2: CGSize(width: 1440, height: 1080), .screen(0): CGSize(width: 2880, height: 1800), .guest("a"): CGSize(width: 1080, height: 1920)]
    private let frames: [(FrameShape, CGSize)] = [(.native, CGSize(width: 3840, height: 2160)), (.wide, CGSize(width: 1920, height: 1080)), (.tall, CGSize(width: 1080, height: 1920)), (.native, CGSize(width: 1920, height: 1440))]

    // MARK: On disk

    func testLastReleasesFileReadsAsBefore() throws {
        let old = #"{"changes":[{"at":0,"scene":{"box":{"width":0.46,"x":0.73,"y":0.3},"mode":"overlay"}},{"at":4,"scene":{"box":{"width":0.25,"x":0.85,"y":0.82},"crop":[[0,0.1],[1,0.8]],"fill":true,"mode":"background","source":1,"zoom":2,"panX":0.5}}],"frame":"tall","schema":"recorder.scene/1"}"#
        let file = try JSONDecoder().decode(SceneFile.self, from: Data(old.utf8))
        XCTAssertEqual(file.changes[0].scene, SceneLayout(mode: .overlay, box: .init(x: 0.73, y: 0.3, width: 0.46)))
        XCTAssertNil(file.changes[1].scene.arrangement)
        XCTAssertEqual(file.changes[1].scene.source, 1)
        let a = try JSONSerialization.jsonObject(with: JSONEncoder().encode(file)) as? NSDictionary, b = try JSONSerialization.jsonObject(with: Data(old.utf8)) as? NSDictionary
        XCTAssertEqual(a, b, "Written back as it was, with nothing new in it")
    }

    func testCardsRoundTrip() throws {
        var scene = SceneLayout().arranged(.speaker, has: three + [.guest("6F1C")], main: .guest("6F1C"), .wide).hiding(.camera2, has: three + [.guest("6F1C")], .wide)
        scene = scene.knowing(CGRect(x: 0.25, y: 0.25, width: 0.25, height: 0.5), in: .me)
        let data = try JSONEncoder().encode(SceneFile(changes: [.init(at: 0, scene: scene)]))
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: data).changes[0].scene, scene)
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        for want in ["recorder.scene/2", "\"guest:6F1C\"", "\"screen:0\"", "\"camera2\"", "\"speaker\"", "\"hidden\":true"] { XCTAssertTrue(text.contains(want), want) }
        XCTAssertNil(CardSource(word: "screen:x"))
        XCTAssertNil(CardSource(word: "someone"))
        XCTAssertEqual(CardSource(word: "guest:a:b"), .guest("a:b"))
    }

    // MARK: Where they go

    func testEveryArrangementInEveryFrame() {
        for (shape, frame) in frames {
            for arrangement in Arrangement.allCases {
                for has in [three, [.me, .screen(0)], [.me, .camera2], three + [.guest("a")]] as [[CardSource]] {
                    for main in has {
                        for (fill, side) in [(nil, nil), (true, nil), (nil, .first), (nil, .last), (true, .last)] as [(Bool?, ScreenSide?)] {
                            var scene = SceneLayout().arranged(arrangement, has: has, main: main, shape)
                            scene.fill = fill
                            guard scene.arrangement != nil else { XCTAssertEqual(scene, SceneLayout(box: scene.box, fill: fill)); continue }
                            scene.screenSide = side
                            let places = scene.places(in: frame) { self.sizes[$0] }, what = "\(shape) \(arrangement) \(has) \(main) \(fill ?? false) \(side?.rawValue ?? "")"
                            XCTAssertEqual(Set(places.map(\.source)), Set(scene.shownCards), what)
                            let all = CGRect(origin: .zero, size: frame).insetBy(dx: -0.01, dy: -0.01)
                            for p in places {
                                XCTAssertTrue(all.contains(p.box), "\(what): \(p) is outside")
                                XCTAssertTrue(p.picture.insetBy(dx: -0.01, dy: -0.01).contains(p.box), "\(what): \(p) shows an empty edge")
                                let size = sizes[p.source]!
                                XCTAssertEqual(p.picture.width / p.picture.height, size.width / size.height, accuracy: 0.001, "\(what): \(p) is stretched")
                                if p.source.isScreen, fill == nil { XCTAssertEqual(p.box, p.picture, "\(what): all of the screen shows") }
                            }
                            for (i, a) in places.enumerated() {
                                for b in places.dropFirst(i + 1) where arrangement != .speaker || i > 0 { XCTAssertFalse(a.box.insetBy(dx: 0.01, dy: 0.01).intersects(b.box), "\(what): \(a.source) and \(b.source) overlap") }
                            }
                            for card in scene.shownCards where scene.shownCards.count > 1 {
                                let less = scene.hiding(card, has: has, shape)
                                XCTAssertFalse(less.arrangement == nil ? less.mode == .camera && card == .me : less.places(in: frame) { self.sizes[$0] }.contains { $0.source == card }, "\(what): \(card) is hidden")
                                XCTAssertTrue(less.showing(card, has: has, shape).shows(card), "\(what): \(card) is back")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Screen Beside: the screen big at one side, everybody else in a column next to it. In a vertical frame, in a row under it.
    func testScreenBeside() throws {
        let has = three + [.guest("a")]
        func boxes(_ side: ScreenSide?, _ shape: FrameShape, _ frame: CGSize) throws -> (screen: CGRect, people: [CGRect]) {
            var scene = SceneLayout().arranged(.beside, has: has, shape)
            scene.screenSide = side
            let places = scene.places(in: frame) { self.sizes[$0] }
            return (try XCTUnwrap(places.first { $0.source.isScreen }).box, [.me, .guest("a"), .camera2].compactMap { s in places.first { $0.source == s }?.box })
        }
        let wide = CGSize(width: 1920, height: 1080), tall = CGSize(width: 1080, height: 1920)
        let left = try boxes(nil, .wide, wide)
        XCTAssertEqual(left.people.count, 3)
        for p in left.people {
            XCTAssertGreaterThan(p.minX, left.screen.maxX)
            XCTAssertEqual(p.minX, left.people[0].minX, accuracy: 0.001, "One column")
            XCTAssertGreaterThan(left.screen.width, p.width * 2)
        }
        XCTAssertEqual(left.people.map(\.minY), left.people.map(\.minY).sorted(), "You on top")
        let right = try boxes(.last, .wide, wide)
        for p in right.people { XCTAssertLessThan(p.maxX, right.screen.minX) }
        XCTAssertEqual(right.screen.size.width, left.screen.size.width, accuracy: 0.001)
        let top = try boxes(nil, .tall, tall), bottom = try boxes(.last, .tall, tall)
        for p in top.people { XCTAssertGreaterThan(p.minY, top.screen.maxY) }
        for p in bottom.people { XCTAssertLessThan(p.maxY, bottom.screen.minY) }
        // One person: no tall sliver.
        let one = SceneLayout().arranged(.beside, has: [.me, .screen(0)], .wide).places(in: wide) { self.sizes[$0] }
        XCTAssertLessThan(try XCTUnwrap(one.first { $0.source == .me }).box.height, 1080 * 0.7)
    }

    func testScreenSideIsSavedAndKept() throws {
        var scene = SceneLayout().arranged(.beside, has: three, .wide)
        let plain = String(decoding: try JSONEncoder().encode(scene), as: UTF8.self)
        XCTAssertTrue(plain.contains("\"beside\"") && !plain.contains("screenSide"), plain)
        XCTAssertEqual(scene.mode, .background, "What a version without cards shows")
        scene.screenSide = .last
        XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene)), scene)
        XCTAssertEqual(scene.arranged(.stage, has: three, .wide).screenSide, .last, "Kept from one layout to the next")
        XCTAssertNil(scene.inMode(.overlay, .wide).screenSide)
        XCTAssertEqual(LayoutChoices.sides(scene, tall: false).map(\.title), ["Screen on the Left", "Screen on the Right"])
        XCTAssertEqual(LayoutChoices.sides(scene, tall: false).map(\.on), [false, true])
        XCTAssertEqual(LayoutChoices.sides(scene, tall: true).map(\.title), ["Screen on Top", "Screen at the Bottom"])
        XCTAssertTrue(LayoutChoices.sides(SceneLayout().arranged(.speaker, has: three, .wide), tall: false).isEmpty)
        XCTAssertTrue(LayoutChoices.sides(SceneLayout().arranged(.side, has: three, main: .camera2, .wide), tall: false).isEmpty, "No screen in it")
    }

    /// One click, one key, and only what fits who is there.
    func testQuickLayouts() {
        func quick(_ has: [CardSource], _ now: SceneLayout = SceneLayout()) -> [String] { LayoutChoices.quick(now, has: has, .wide).map { "\($0.key) \($0.choice.title)" } }
        XCTAssertEqual(quick([.me]), [])
        XCTAssertEqual(quick([.me, .guest("a")]), ["1 Just Me", "4 Side by Side", "5 Stacked", "6 Speaker, Guest Big"])
        XCTAssertEqual(quick([.me, .screen(0)]), ["1 Just Me", "2 Screen Over Me", "3 Me Over Screen", "4 Side by Side", "5 Stacked", "7 Screen Beside", "8 Screen Stage"])
        XCTAssertEqual(quick([.me, .guest("a"), .screen(0)]).count, 8)
        for (_, choice) in LayoutChoices.quick(SceneLayout(), has: three + [.guest("a")], .wide) {
            XCTAssertEqual(LayoutChoices.quick(choice.scene, has: three + [.guest("a")], .wide).filter(\.choice.on).map(\.choice.title), [choice.title])
        }
    }

    func testPartners() {
        XCTAssertEqual(SceneLayout().arranged(.side, has: three, .wide).shownCards, [.me, .screen(0)])
        XCTAssertEqual(SceneLayout().arranged(.side, has: three, main: .camera2, .wide).shownCards, [.me, .camera2])
        XCTAssertEqual(SceneLayout().arranged(.side, has: three + [.guest("a")], .wide).shownCards, [.me, .guest("a")])
        XCTAssertTrue(SceneLayout().arranged(.side, has: [.me], .wide).isJustMe, "Nobody to be beside")
        XCTAssertTrue(SceneLayout().arranged(.side, has: [.me, .camera2], .wide).hiding(.camera2, has: [.me, .camera2], .wide).isJustMe)
        XCTAssertEqual(SceneLayout().showing(.camera2, has: three, .tall).arrangement, .stack, "Vertical is stacked")
        let solo = SceneLayout().arranged(.solo, has: three, main: .camera2, .wide)
        XCTAssertTrue(solo.hiding(.camera2, has: three, .wide).isJustMe)
        XCTAssertEqual(SceneLayout().hiding(.me, has: three, .wide), SceneLayout(), "The last card stays")
        XCTAssertEqual(SceneLayout(mode: .overlay).hiding(.me, has: three, .wide).shownCards, [.screen(0)])
    }

    /// A camera that isn't there leaves no hole.
    func testMissingCardLeavesNoHole() {
        let frame = CGSize(width: 1920, height: 1080), side = SceneLayout().arranged(.side, has: three, main: .camera2, .wide)
        let alone = side.places(in: frame) { $0 == .me ? self.sizes[.me] : nil }
        XCTAssertEqual(alone.map(\.box), [CGRect(origin: .zero, size: frame)])
        let solo = SceneLayout().arranged(.solo, has: three, main: .camera2, .wide)
        XCTAssertEqual(solo.places(in: frame) { $0 == .me ? self.sizes[.me] : nil }.map(\.source), [.me])
        XCTAssertTrue(solo.places(in: frame) { _ in nil }.isEmpty)
    }

    func testFaceIsKept() {
        let frame = CGSize(width: 1920, height: 1080)
        let side = SceneLayout().arranged(.side, has: three, main: .camera2, .wide)
        func shown(_ scene: SceneLayout, mirrored: Set<CardSource> = []) -> CGRect {
            let p = scene.places(in: frame, mirrored: mirrored) { self.sizes[$0] }.first { $0.source == .me }!
            return CGRect(x: (p.box.minX - p.picture.minX) / p.picture.width, y: 0, width: p.box.width / p.picture.width, height: 1)
        }
        XCTAssertEqual(shown(side).midX, 0.5, accuracy: 0.001, "From the middle")
        let middle = CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.4), left = CGRect(x: 0.05, y: 0.2, width: 0.2, height: 0.4)
        XCTAssertEqual(shown(side.knowing(middle, in: .me)).midX, 0.5, accuracy: 0.001, "Already in it")
        XCTAssertTrue(shown(side.knowing(left, in: .me)).insetBy(dx: -0.001, dy: 0).contains(left))
        XCTAssertEqual(shown(side.knowing(left, in: .me)).minX, 0.05, accuracy: 0.001, "No further than it needs")
        let other = CGRect(x: 1 - left.maxX, y: left.minY, width: left.width, height: left.height)
        XCTAssertTrue(shown(side.knowing(left, in: .me), mirrored: [.me]).insetBy(dx: -0.001, dy: 0).contains(other), "The other way around in a flipped picture")
    }

    // MARK: Editing

    func testStretches() {
        let side = SceneLayout().arranged(.side, has: three, .wide)
        var f = SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 2, scene: side), .init(at: 3, scene: side.knowing(CGRect(x: 0, y: 0, width: 0.1, height: 0.1), in: .me)), .init(at: 5, scene: SceneLayout(mode: .overlay))])
        XCTAssertEqual(f.shown(in: 8).map(\.range), [.init(start: 2, end: 5), .init(start: 5, end: 8)], "Knowing a face doesn't divide it")
        XCTAssertEqual(f.ranges(with: .screen(0), in: .init(start: 1, end: 7)), [.init(start: 2, end: 7)])
        f.change(f.shown(in: 8)[0]) { $0.arranged(.stack, has: self.three, .wide) }
        XCTAssertEqual(f.shown(in: 8).map(\.scene.label), ["Stacked", "Screen over me"])
        f.move(f.shown(in: 8)[0], start: false, to: 4, in: 8)
        XCTAssertTrue(f.scene(at: 4.5).isJustMe)
        XCTAssertFalse(f.isPlain)
    }

    func testChoices() {
        func titles(_ has: [CardSource], _ about: CardSource? = nil, _ now: SceneLayout = SceneLayout()) -> [[String]] { LayoutChoices.all(now, has: has, about: about, .wide).map { $0.map(\.title) } }
        XCTAssertEqual(titles([.me]), [])
        XCTAssertEqual(titles([.me, .camera2]), [["Just Me"], ["Side by Side", "Stacked", "Speaker, Me Big", "Speaker, Camera 2 Big", "Only Camera 2"], ["Show Camera 2"]])
        XCTAssertEqual(titles(three, .screen(0), SceneLayout(mode: .overlay)), [["Just Me", "Screen Over Me", "Me Over Screen"], ["Full Screen", "Side by Side", "Stacked", "Speaker", "Screen Beside", "Screen Stage"], ["Show Camera 2", "Hide Screen"]])
        let on = LayoutChoices.all(SceneLayout().arranged(.stage, has: three, .wide), has: three, .wide).flatMap { $0 }.filter(\.on).map(\.title)
        XCTAssertEqual(on, ["Screen Stage"])
    }

    // MARK: Drawn

    /// Every layout and frame, exported and looked at: the same as `--selftest layouts`.
    func testEveryLayoutExports() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wrong = try await LayoutCheck.check(dir)
        XCTAssertEqual(wrong, [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 42)
    }

    // MARK: In the editor and the live picture

    private func movie(_ url: URL, _ color: CIColor) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let buffer = try XCTUnwrap(out)
        CIContext().render(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 640, height: 360)), to: buffer)
        let w = ScreenWriter(url: url)
        for i in 0..<240 {
            w.append(buffer, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(3))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 8) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    /// 8 seconds with a camera 2, open in the editor.
    @MainActor private func open(screen: Bool = false, podcast: Bool = true) async throws -> (EditorModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        try await movie(url, .red)
        try await movie(url.deletingLastPathComponent().appendingPathComponent("REC_2.mov"), .green)
        if screen {
            try await movie(SceneFile.screenURL(for: url), .blue)
            try SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 1, scene: SceneLayout(mode: .overlay)), .init(at: 3, scene: SceneLayout())]).save(for: url)
        }
        var file = try Edit.load(for: url), t = Timeline()
        t.angles = ["REC_1.mov": [.init(file: "REC_2.mov", offset: 0)]]
        file.timeline = t
        try file.save(for: url)
        var item = await TakeLibrary.item(url)
        item.podcast = podcast
        let edit = EditorModel(item)
        XCTAssertTrue(edit.player.isMuted, "tests make no sound")
        for _ in 0..<100 where edit.media == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(edit.media)
        return (edit, dir)
    }

    @MainActor private func pick(_ edit: EditorModel, _ title: String, at t: Double) throws {
        edit.lay(try XCTUnwrap(edit.layoutChoices(at: t).flatMap { $0 }.first { $0.title == title }, title).scene, at: t)
    }

    @MainActor func testLayoutRow() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(edit.hasScreen)
        XCTAssertTrue(edit.hasLayouts, "Two cameras are enough for the row")
        XCTAssertEqual(edit.layoutParts, [])

        try pick(edit, "Side by Side", at: 1)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 6)], "For 5 seconds")
        try pick(edit, "Stacked", at: 3)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 6)], "All of the stretch changes")
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .stack)
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .side, "One step each")
        let part = try XCTUnwrap(edit.layoutParts.first)
        edit.dragLayout(part, start: false, to: 4)
        edit.endDrag("Move Layout")
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 4)])
        edit.undo()
        edit.undo()
        XCTAssertEqual(edit.layoutParts, [])
        edit.redo()
        XCTAssertEqual(edit.layoutParts.count, 1)

        edit.removeSecondCamera()
        XCTAssertFalse(edit.hasLayouts)
        XCTAssertTrue(edit.timeline.scenes?["REC_1.mov"]?.allSatisfy { $0.scene.isJustMe } ?? true, "Its card goes with it")
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .side)
        try pick(edit, "Just Me", at: 2)
        XCTAssertEqual(edit.layoutParts, [])
    }

    /// Nothing next to it is written over, and Fill only changes a screen.
    @MainActor func testLayoutRowWithScreen() async throws {
        let (edit, dir) = try await open(screen: true)
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 3)])
        try pick(edit, "Screen Stage", at: 0)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 0, end: 1), .init(start: 1, end: 3)], "Until the next one")
        XCTAssertEqual(edit.fills(at: 0.5), false)
        edit.toggleFill(at: 0.5)
        XCTAssertEqual(edit.fills(at: 0.5), true)
        XCTAssertNil(edit.fills(at: 2), "Floating")
        try pick(edit, "Hide Camera 2", at: 0.5)
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.shownCards, [.me, .screen(0)])
        for (name, view, size) in [("layout-picker", AnyView(LayoutPicker(edit: edit, time: 0.5)), CGSize(width: 500, height: 420)), ("layout-row", AnyView(EditTimeline(edit: edit)), CGSize(width: 1000, height: 300))] {
            let host = NSHostingView(rootView: view.foregroundStyle(.white).background(Color(white: 0.15)).environment(\.colorScheme, .dark))
            if name == "layout-picker" { XCTAssertLessThan(host.fittingSize.height, size.height) }
            guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { continue }
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            try await Task.sleep(for: .seconds(0.6))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor func testLive() {
        let scene = SceneModel()
        scene.podcast = true
        var at: Double? = 0, steps = 0
        scene.time = { at }
        scene.willChange = { _ in steps += 1 }
        XCTAssertEqual(scene.sources, [.me])
        scene.secondChanged(CGSize(width: 1280, height: 720))
        scene.begin()
        at = 2
        scene.use(scene.scene.arranged(.side, has: scene.sources, .wide))
        XCTAssertTrue(scene.showsSecond)
        XCTAssertFalse(scene.isMode(.camera))
        at = 3
        scene.knows(CGRect(x: 0, y: 0.2, width: 0.2, height: 0.3), in: .me)
        XCTAssertEqual(steps, 1, "Finding a face isn't a step")
        XCTAssertEqual(scene.file.shown(in: 9).map(\.range), [.init(start: 2, end: 9)])
        scene.secondChanged(nil)
        XCTAssertFalse(scene.showsSecond, "Unplugged")
        scene.secondChanged(CGSize(width: 1280, height: 720))
        XCTAssertTrue(scene.showsSecond, "And back")
        at = 5
        scene.set(.camera)
        XCTAssertTrue(scene.isMode(.camera))
        XCTAssertEqual(scene.file.shown(in: 9).map(\.range), [.init(start: 2, end: 5)])
        scene.use(scene.scene.arranged(.stack, has: scene.sources, .wide))
        scene.secondRemoved()
        XCTAssertTrue(scene.scene.isJustMe)
    }

    /// The Studio's live controls: a layout on each number, the screen's side and Fill. Each is one step, and undone whole.
    @MainActor func testLiveScreenControls() {
        let scene = SceneModel(), was = UserDefaults.standard.object(forKey: "screenFill")
        defer { UserDefaults.standard.set(was, forKey: "screenFill"); scene.screen.onChange?(nil, nil) }
        scene.podcast = true
        scene.fill = false
        var at: Double? = 0, steps: [SceneModel.Saved] = []
        scene.time = { at }
        scene.begin()
        XCTAssertFalse(scene.quick(7), "No screen to put beside anybody")
        scene.linkedChanged("a")
        XCTAssertEqual(scene.arrangement, .side)
        at = 2
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        XCTAssertEqual(scene.arrangement, .beside, "Two people and a screen: the screen is big")
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .guest("a"), .screen(0)])
        scene.willChange = { _ in steps.append(scene.saved) }
        at = 4
        scene.put(.last)
        scene.put(.last)
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(scene.file.scene(at: 5).screenSide, .last)
        XCTAssertNil(scene.file.scene(at: 3).screenSide)
        at = 6
        scene.fill = true
        XCTAssertEqual(scene.file.scene(at: 7).fill, true)
        XCTAssertEqual(steps.count, 2)
        scene.restore(steps[1])
        XCTAssertFalse(scene.fill, "Undo takes Fill back, live too")
        XCTAssertEqual(scene.screenSide, .last)
        XCTAssertEqual(steps.count, 2, "Undoing isn't a step")
        at = 8
        XCTAssertTrue(scene.quick(8))
        XCTAssertEqual(scene.file.scene(at: 9).arrangement, .stage)
        XCTAssertTrue(scene.quick(1))
        XCTAssertTrue(scene.scene.isJustMe)
        scene.put(.first)
        XCTAssertEqual(steps.count, 4, "Only you: the screen has no side")
    }

    /// A guest who comes while a screen shows joins it. The screen stays.
    @MainActor func testAGuestJoinsAScreen() {
        let scene = SceneModel()
        defer { scene.screen.onChange?(nil, nil) }
        scene.podcast = true
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        scene.set(.overlay)
        scene.linkedChanged("a")
        XCTAssertEqual(scene.arrangement, .beside)
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .guest("a"), .screen(0)])
    }

    @MainActor func testLivePicture() {
        let model = AppModel.shared, scene = model.scene
        let view = PreviewNSView(model: model)
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 450)
        model.room = .podcast
        defer { scene.secondRemoved(); scene.set(.camera); model.room = .record }
        view.layout()
        XCTAssertNil(view.menu(at: CGPoint(x: 400, y: 225)), "Only you")
        scene.secondChanged(CGSize(width: 1280, height: 720))
        scene.use(scene.scene.arranged(.side, has: scene.sources, .native))
        view.layout()
        let me = view.menu(at: CGPoint(x: 100, y: 225))?.items.map(\.title) ?? [], two = view.menu(at: CGPoint(x: 700, y: 225))?.items.map(\.title) ?? []
        XCTAssertTrue(me.contains("Just Me") && me.contains("Hide Me") && !me.contains("Remove Camera 2"), "\(me)")
        XCTAssertTrue(two.contains("Full Screen") && two.contains("Hide Camera 2") && two.contains("Remove Camera 2"), "\(two)")

        // The Record room is as it was: only you, and no menu. Back in the Podcast room, both are there again.
        model.room = .record
        view.layout()
        XCTAssertNil(scene.arrangement)
        XCTAssertEqual(scene.sources, [.me])
        XCTAssertFalse(scene.showsSecond)
        XCTAssertNil(view.menu(at: CGPoint(x: 400, y: 225)))
        model.room = .cutting
        XCTAssertFalse(model.inPodcast, "Another room keeps the last one with the camera")
        model.room = .podcast
        XCTAssertEqual(scene.arrangement, .side)
        XCTAssertTrue(scene.showsSecond)
    }

    /// Markers and the room are saved in the take. A take from the Record room is saved as before.
    func testMarkers() throws {
        let info = TakeSession.Info(startedAt: Date(timeIntervalSince1970: 0), movieFile: "a.mov", wavFile: "a.wav", width: 1920, height: 1080, fps: 30, codec: "hevc", droppedFrames: 0, camera: "C", mic: "M", sampleRate: 48000)
        let s = TakeSession(info: info, script: nil)
        let plain = try XCTUnwrap(String(data: s.take(at: 9).jsonData(), encoding: .utf8))
        XCTAssertFalse(plain.contains("markers") || plain.contains("studio"))
        s.podcast = true
        XCTAssertTrue(s.marker(at: 5))
        let before = s.saved
        XCTAssertTrue(s.marker(at: 2))
        XCTAssertFalse(s.marker(at: 2.1), "Pressed twice")
        let back = try JSONDecoder().decode(Take.self, from: s.take(at: 9).jsonData())
        XCTAssertTrue(back.podcast)
        XCTAssertEqual(back.markers, [2, 5])
        s.saved = before
        XCTAssertEqual(s.markers, [5], "Undone")
    }

    /// A take from the Record room with a second camera has no Layout row, as before.
    @MainActor func testRecordTakeIsAsBefore() async throws {
        let (edit, dir) = try await open(screen: true, podcast: false)
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(edit.hasScreen)
        XCTAssertFalse(edit.layoutChoices(at: 2).joined().contains { $0.title.contains("Camera 2") })
        let part = try XCTUnwrap(edit.layoutParts.first)
        edit.setScreen(part, .background)
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.mode, .background)
        XCTAssertNil(edit.layoutParts.first?.shown.scene.arrangement)
        XCTAssertFalse(edit.canShowScreen(at: 2))
        XCTAssertTrue(edit.canShowScreen(at: 5))
        edit.showScreen(at: 5, .overlay)
        XCTAssertEqual(edit.layoutParts.count, 2)
    }
}
