import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Pictures of the second camera's jobs, live and in the editor, for a person to look at. Only when DESK_SHOTS names a folder.
/// The cameras are made up, the pictures are drawn, and no window is on the screen.
@MainActor final class DeskShots: XCTestCase {
    private var out = "", dir: URL!, model: AppModel!
    /// What the editor's player would show.
    private var playing: CGImage?
    static let phone = JobCamera(id: "phone", name: "iPhone Camera", isPhone: true, hasDesk: true)

    override func setUp() async throws {
        guard let folder = ProcessInfo.processInfo.environment["DESK_SHOTS"] else { throw XCTSkip("no DESK_SHOTS") }
        out = folder
        _ = NSApplication.shared
        Look.shared.pick(.dusk)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-shots-\(UUID().uuidString)")
        for key in ["filmed.desk", "filmed.board"] { UserDefaults.standard.removeObject(forKey: key) }
        model = Self.make()
    }

    override func tearDown() async throws {
        guard let dir else { return }
        model.scene.film(nil)
        for key in ["filmed.desk", "filmed.board", "secondJob"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
    }

    static func make(_ camera: String = "Main camera") -> AppModel {
        let model = AppModel(engine: PretendEngine())
        model.scene.makesKeys = false
        model.scene.frame = .wide
        model.pretend((DeviceInfo(id: "camera", name: camera), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        model.room = .record
        return model
    }

    /// Puts the drawn pictures where the cameras' would be: those are shown by the graphics card, which is not in a picture of a window.
    static func paint(_ host: NSView, _ model: AppModel, me: CGImage, filmed: CGImage?) {
        func find(_ v: NSView) -> PreviewNSView? { v as? PreviewNSView ?? v.subviews.lazy.compactMap(find).first }
        guard let view = find(host) else { return }
        view.layoutSubtreeIfNeeded()
        func walk(_ l: CALayer) {
            if l is AVCaptureVideoPreviewLayer { l.contents = me; l.contentsGravity = .resizeAspectFill }
            if l is AVSampleBufferDisplayLayer { l.contents = model.scene.filmed.flatMap { one in filmed.map { FilmedPicture.image($0, one) } }; l.contentsGravity = .resize }
            // A picture of a window draws the layers in the order they were added. On screen it is this order.
            if let all = l.sublayers, all.contains(where: { $0.zPosition != 0 }) { l.sublayers = all.enumerated().sorted { ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset) }.map(\.element) }
            l.sublayers?.forEach(walk)
        }
        view.layer.map(walk)
    }

    static func play(_ view: NSView, _ image: CGImage) {
        if let l = view.layer as? AVPlayerLayer {
            let over = CALayer()
            (over.frame, over.contents, over.contentsGravity) = (l.bounds, image, .resizeAspect)
            l.addSublayer(over)
        }
        view.subviews.forEach { play($0, image) }
    }

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    static func picture(_ view: some View, _ size: CGSize, wait: Double = 0.7, then: (NSView) -> Void = { _ in }) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(wait))
        then(host)
        try await Task.sleep(for: .milliseconds(60))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    private func save(_ view: some View, _ size: CGSize, _ name: String, filmed: CGImage? = nil, wait: Double = 0.7) async throws {
        let me = SizedTakes.picture(CGSize(width: 1280, height: 720)) { c, s in DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.72), tall: 0.42) }, model = model!
        let rep = try await Self.picture(view, size, wait: wait) { [playing] in Self.paint($0, model, me: me, filmed: filmed); if let playing { Self.play($0, playing) } }
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    private func pretend(_ one: JobCamera, _ job: CameraJob?) { model.pretend(second: one, job, as: DeviceInfo(id: one.id, name: one.name)) }

    private func film(_ job: CameraJob, _ image: CGImage) async throws {
        pretend(Self.phone, job)
        model.scene.film(job.kind)?.film(SizedTakes.buffer(image), at: nil)
        for _ in 0..<200 where model.scene.filmSize == nil || job == .board && model.scene.search != .found { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(model.scene.filmSize)
    }

    /// The Picture panel by itself: a phone is there, each job, and what can't be done.
    func testSourcesGuide() async throws {
        let scene = model.scene
        let area = CGSize(width: 800, height: 450)
        let first = DrawnDesk.desk(), second = DrawnDesk.filmedBoard()
        let face = SizedTakes.picture(CGSize(width: 1280, height: 720)) { c, s in
            DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.72), tall: 0.42)
        }
        let images: [CardSource: CGImage] = [.me: face, .screen(0): first, .screen(1): second]
        scene.ask = { $0.onChange?(area, nil) }
        scene.addScreen()
        scene.addScreen()
        defer { scene.removeScreens() }
        for (i, title) in [
            "Choose Sources to see the cameras and screens in this take.",
            "Choose a screen to feature it. The others keep recording.",
            "Click Show all to return to both screens.",
            "Drag the divider to give one more room. Double-click to reset."
        ].enumerated() {
            if i == 1 { scene.focus(.screen(1)) }
            if i == 2 { scene.showAllSources() }
            if i == 3 { scene.resizeMonitors(0.68) }
            let places = scene.scene.places(in: area) { _ in area }
            let view = VStack(spacing: 12) {
                Text(title).font(.system(size: 21, weight: .medium))
                LiveSourceControls(model: model, scene: scene)
                ZStack(alignment: .topLeading) {
                    Color.black
                    ForEach(places, id: \.source) { place in
                        if let image = images[place.source] {
                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                                .frame(width: place.box.width, height: place.box.height)
                                .clipShape(RoundedRectangle(cornerRadius: place.radius))
                                .position(x: place.box.midX, y: place.box.midY)
                        }
                    }
                    if i != 1 {
                        Capsule().fill(.white).frame(width: 5, height: 34)
                            .position(x: area.width * scene.monitorSplit, y: area.height / 2)
                    }
                }.frame(width: area.width, height: area.height)
            }.frame(width: 1088, height: 612).background(Color(white: 0.14)).foregroundStyle(.white)
            try await save(view, CGSize(width: 1088, height: 612), "sources-\(i)", wait: 0.3)
        }
        let thumbs = PresenterRailThumbnails()
        for (source, image) in images { thumbs.put(image, for: source) }
        let items = [
            PresenterSource(source: .me, name: "Camera", status: .recording, icon: "video", shown: true),
            PresenterSource(source: .screen(0), name: "Desk", status: .recording, icon: "deskview", shown: true),
            PresenterSource(source: .screen(1), name: "Display", status: .recording, icon: "display", shown: true)
        ]
        for expanded in [false, true] {
            let railSize = CGSize(width: PresenterSourceRail.width(expanded: expanded), height: PresenterSourceRail.height(for: 3, expanded: expanded))
            let view = VStack(spacing: 10) {
                Text(expanded ? "Expand the stack. Check Recording under every source." : "In Presenter, click a thumbnail to switch views.")
                    .font(.system(size: 21, weight: .medium))
                HStack {
                    Image(decorative: expanded ? first : second, scale: 1).resizable().scaledToFit().frame(width: 720, height: 405)
                    PresenterSourceRail(sources: items, focused: expanded ? .screen(0) : .screen(1), activeSpeaker: false,
                        canUseActiveSpeaker: true, expanded: expanded, size: railSize, focus: { _ in }, showAll: {},
                        showSpeaker: {}, toggleExpanded: {}, hover: {}, thumbnails: thumbs)
                }
            }.frame(width: 1088, height: 612).background(Color(white: 0.14)).foregroundStyle(.white)
            try await save(view, CGSize(width: 1088, height: 612), expanded ? "sources-5" : "sources-4", wait: 0.3)
        }
    }

    func testAngleGuide() async throws {
        let canvas = CGSize(width: 1088, height: 612)
        model.clock.width = 1280
        model.clock.height = 720
        model.clock.fps = 30
        for (i, text) in [
            "Click Add camera between the camera and mic.",
            "Choose the second device. Open Picture and expand Camera 2.",
            "Remove camera keeps the angle you filmed. Switch with 1 and 2 in the editor."
        ].enumerated() {
            pretend(Self.phone, i == 1 ? .angle : nil)
            let view = VStack(spacing: 14) {
                Text(text).font(.system(size: 20, weight: .semibold))
                CameraControls(model: model, scene: model.scene)
                HStack(alignment: .top) {
                    PreviewView(model: model, home: false)
                        .frame(width: 620, height: 349).clipShape(RoundedRectangle(cornerRadius: 14))
                    CameraPanel(model: model, clock: model.clock, scene: model.scene)
                        .frame(width: 350).glass()
                }
                Spacer(minLength: 0)
            }.padding(22).frame(width: canvas.width, height: canvas.height).background(Color(white: 0.16)).foregroundStyle(.white)
            try await save(view, canvas, "angle-\(i)", wait: 0.45)
        }
    }

    func testPanel() async throws {
        func panel(_ name: String, _ height: Double = 760) async throws {
            try await save(CameraPanel(model: model, clock: model.clock, scene: model.scene).frame(maxHeight: .infinity, alignment: .top).background(Color(white: 0.16)).foregroundStyle(.white), CGSize(width: 350, height: height), name, wait: 0.3)
        }
        pretend(Self.phone, nil)
        try await panel("panel-1-phone-there")
        try await film(.desk, DrawnDesk.desk())
        try await panel("panel-2-desk")
        try await film(.board, DrawnDesk.filmedBoard())
        try await panel("panel-3-board")
        model.scene.film(nil)
        pretend(JobCamera(id: "old", name: "Old iPhone", isPhone: true), .desk)
        model.scene.film(.desk)
        try await panel("panel-4-no-desk-view")
        model.scene.film(nil)
        pretend(JobCamera(id: "camera", name: "iPhone Camera", isPhone: true, hasDesk: true), nil)
        try await panel("panel-5-phone-is-camera-1")
    }

    func testLive() async throws {
        let full = CGSize(width: 1440, height: 900), half = CGSize(width: 1100, height: 700), small = Fit.smallest
        let desk = DrawnDesk.desk(), board = DrawnDesk.filmedBoard()
        func shot(_ size: CGSize, _ name: String, _ filmed: CGImage) async throws {
            try await save(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).foregroundStyle(.white).ignoresSafeArea(), size, name, filmed: filmed)
        }
        try await film(.desk, desk)
        for (size, name) in [(full, "full"), (half, "half"), (small, "small")] {
            model.showCamera = false
            try await shot(size, "live-desk-\(name)", desk)
            model.showCamera = true
            try await shot(size, "live-desk-panel-\(name)", desk)
        }
        model.showCamera = false
        try await film(.board, board)
        try await shot(full, "live-board-full", board)
        model.scene.straightening = true
        for (size, name) in [(full, "full"), (half, "half"), (small, "small")] { try await shot(size, "live-corners-\(name)", board) }
        model.scene.straightening = false
        model.room = .home
        try await shot(full, "home-board-full", board)
        try await shot(small, "home-board-small", board)
    }

    func testEditor() async throws {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 1280, height: 720), screen: nil, seconds: 6, codec: .h264)
        let face = SizedTakes.buffer(SizedTakes.picture(CGSize(width: 1280, height: 720)) { c, s in DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.72), tall: 0.42) })
        try FileManager.default.removeItem(at: movie)
        try await LayerRenderTests.movie(movie, size: CGSize(width: 1280, height: 720), codec: .h264, seconds: 6, fps: 10) { _ in face }
        let board = SizedTakes.buffer(DrawnDesk.filmedBoard()), has: [CardSource] = [.me, .screen(1)]
        try await LayerRenderTests.movie(SceneFile.monitorURL(for: movie, 1), size: DrawnDesk.raw, codec: .h264, seconds: 6, fps: 10) { _ in board }
        let over = SceneLayout().arranged(.round, has: has, main: .screen(1), .wide)
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: over.hiding(.screen(1), has: has, .wide)), .init(at: 1, scene: over), .init(at: 4, scene: over.hiding(.me, has: has, .wide))],
                      filmed: [FilmedScreen(screen: 1, kind: .board, corners: DrawnDesk.corners(), clear: true)]).save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        defer { e.close() }
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        e.seek(2)
        let item = try XCTUnwrap(e.player.currentItem), maker = AVAssetImageGenerator(asset: item.asset)
        maker.videoComposition = item.videoComposition
        maker.appliesPreferredTrackTransform = true
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        playing = try await maker.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image
        defer { playing = nil }
        model.edit = e
        model.room = .cutting
        for (size, name) in [(CGSize(width: 1500, height: 920), "full"), (CGSize(width: 1100, height: 720), "half"), (Fit.smallest, "small")] {
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).foregroundStyle(.white).ignoresSafeArea()
            e.straightening = nil
            try await save(view, size, "editor-board-\(name)", wait: 1)
            e.straightening = 2
            try await save(view, size, "editor-corners-\(name)", wait: 1)
        }
        model.edit = nil
    }
}
