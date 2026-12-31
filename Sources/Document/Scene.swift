import CoreGraphics
import Foundation

/// The shape of the finished video. The recording itself is never cropped.
package enum FrameShape: String, Codable, CaseIterable, Identifiable {
    case native, wide, tall
    package var id: String { rawValue }

    package var label: String {
        switch self {
        case .native: return "Frame: camera"
        case .wide: return "Frame: horizontal"
        case .tall: return "Frame: vertical"
        }
    }

    package func size(camera: CGSize) -> CGSize {
        guard self != .native, camera.width > 0, camera.height > 0 else { return camera }
        let shape = self == .wide ? 16.0 / 9 : 9.0 / 16
        var w = Double(camera.width), h = w / shape
        if h > Double(camera.height) { h = Double(camera.height); w = h * shape }
        let grow = max(1, 1080 / min(w, h))
        return CGSize(width: (w * grow / 2).rounded() * 2, height: (h * grow / 2).rounded() * 2)
    }
}

/// How the camera and the screen share the picture.
package struct SceneLayout: Codable, Equatable {
    package enum Mode: String, Codable, CaseIterable {
        /// Just the camera.
        case camera
        /// The screen floats over the camera.
        case overlay
        /// The screen fills the picture and the camera floats over it.
        case background
    }

    /// The floating one: its center and width, as fractions of the frame, from the top left.
    package struct Box: Codable, Equatable {
        package var x: Double, y: Double, width: Double

        package init(x: Double, y: Double, width: Double) {
            self.x = x
            self.y = y
            self.width = width
        }
    }

    /// Two full-width panels in a vertical frame. Nil height shows the shared window at its original aspect ratio.
    package struct Stack: Codable, Equatable {
        package var height: Double?
        /// Position within the overflow of a panel, from -1 (left/top) to 1 (right/bottom).
        package var screenPan: CGPoint = .zero
        package var cameraPan: CGPoint = .zero

        package init(height: Double? = nil, screenPan: CGPoint = .zero, cameraPan: CGPoint = .zero) {
            self.height = height
            self.screenPan = screenPan
            self.cameraPan = cameraPan
        }

        package static let heightRange = 0.12...0.88
    }

    package var mode = Mode.camera
    package var box = Box(x: 0.5, y: 0.5, width: 0.4)
    /// The part of the screen's video that has something in it, as fractions from the top left. nil: all of it.
    package var crop: CGRect?
    /// Behind the camera, the screen covers the whole picture and its edges are cut off.
    package var fill: Bool?
    /// Present on new vertical screen layouts; older takes keep their floating layout.
    package var stack: Stack?
    /// Which of the take's screen files, from 0. nil: the first.
    package var source: Int?
    /// The same for the monitors recorded beside the first screen, from `screen:1`. nil: the first file of each. New in 1.119.
    package var files: [Int]?
    /// How far the camera's picture is zoomed in. nil, or 1: not at all. The recording is never cropped; only the finished picture is. New in 1.41.
    package var zoom: Double?
    /// Where the zoomed picture is looked at, from -1 (left, top) to 1 (right, bottom). nil: the middle. New in 1.41.
    package var panX: Double?, panY: Double?
    /// How the cards share the picture. nil: what `mode` says. New in 1.99.19. `mode` then says what an older version shows, and what this one shows when it doesn't know the word. Never there together with `stack`.
    package var arrangement: Arrangement?
    /// What is in the arrangement, in order. New in 1.99.19. Since 1.99.23 also there without an arrangement, when something in one of the three modes was moved by hand.
    package var cards: [Card]?
    /// Which end the shared screen is at, where a layout has it at one. nil: the layout's own way. New in 1.99.19.
    package var screenSide: ScreenSide?
    /// Space around and between the tiles of Side by side, Stacked and Side by side, screen wider, with round corners. nil, or false: edge to edge, as in every take from before it was there.
    package var gaps: Bool?
    /// How the faces that float over a screen are cut. nil: circles, as in every take from before it was there. New in 1.123.
    package var faces: FaceShape?
    /// The picture behind the tiles: its file's name in the project's assets. nil: the plain color, as in every take from before it was there. It is drawn by who draws the layout, never recorded.
    package var behind: String?
    /// Share of the available space allocated to the first of two monitor tiles.
    package var monitorSplit: Double?
    package static func boundedSplit(_ value: Double) -> Double {
        value.isFinite ? min(0.75, max(0.25, value)) : 0.5
    }

    /// The camera's picture is zoomed in.
    package var isZoomed: Bool { (zoom ?? 1) > 1.0001 }
    package static let mostZoom = 4.0

    package init(mode: Mode = .camera, box: Box = Box(x: 0.5, y: 0.5, width: 0.4), crop: CGRect? = nil, fill: Bool? = nil, source: Int? = nil, files: [Int]? = nil,
                 zoom: Double? = nil, panX: Double? = nil, panY: Double? = nil, stack: Stack? = nil,
                 arrangement: Arrangement? = nil, cards: [Card]? = nil, screenSide: ScreenSide? = nil, gaps: Bool? = nil, faces: FaceShape? = nil, behind: String? = nil) {
        self.faces = faces
        self.behind = behind
        self.gaps = gaps
        self.screenSide = screenSide
        self.arrangement = arrangement
        self.cards = cards
        self.zoom = zoom
        self.panX = panX
        self.panY = panY
        self.source = source
        self.files = files
        self.mode = mode
        self.box = box
        self.crop = crop
        self.fill = fill
        self.stack = stack
    }

    /// An arrangement or a card from a newer version is left out, and the layout is what `mode` says. The take still opens.
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decode(Mode.self, forKey: .mode)
        box = try c.decode(Box.self, forKey: .box)
        crop = try c.decodeIfPresent(CGRect.self, forKey: .crop)
        fill = try c.decodeIfPresent(Bool.self, forKey: .fill)
        stack = try c.decodeIfPresent(Stack.self, forKey: .stack)
        source = try c.decodeIfPresent(Int.self, forKey: .source)
        files = try? c.decodeIfPresent([Int].self, forKey: .files)
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom)
        panX = try c.decodeIfPresent(Double.self, forKey: .panX)
        panY = try c.decodeIfPresent(Double.self, forKey: .panY)
        behind = try? c.decodeIfPresent(String.self, forKey: .behind)
        if !c.contains(.arrangement) {
            // One of the three modes, with something moved by hand.
            cards = (try? c.decodeIfPresent([Card].self, forKey: .cards)).flatMap { $0.contains(where: \.isPlaced) ? $0 : nil }
            return
        }
        guard let known = try? c.decodeIfPresent(Arrangement.self, forKey: .arrangement), let all = try? c.decodeIfPresent([Card].self, forKey: .cards) else { return }
        (arrangement, cards, stack) = (known, all, nil)
        screenSide = try? c.decodeIfPresent(ScreenSide.self, forKey: .screenSide)
        gaps = try? c.decodeIfPresent(Bool.self, forKey: .gaps)
        if let value = try? c.decode(Double.self, forKey: .monitorSplit) {
            monitorSplit = Self.boundedSplit(value)
        }
        // A shape from a newer version: circles.
        faces = try? c.decodeIfPresent(FaceShape.self, forKey: .faces)
    }

    /// Where the crop is, in a picture this size.
    package func visible(_ size: CGSize) -> CGRect {
        let all = CGRect(origin: .zero, size: size)
        guard let crop, crop.width > 0, crop.height > 0 else { return all }
        let r = CGRect(x: crop.minX * size.width, y: crop.minY * size.height, width: crop.width * size.width, height: crop.height * size.height)
        let kept = r.intersection(all)
        return kept.isNull || kept.width < 1 || kept.height < 1 ? all : kept
    }

    package static func box(for mode: Mode, _ shape: FrameShape) -> Box {
        switch (mode, shape) {
        case (.background, .tall): return Box(x: 0.5, y: 0.75, width: 0.9)
        case (.background, _): return Box(x: 0.85, y: 0.82, width: 0.25)
        case (_, .tall): return Box(x: 0.5, y: 0.22, width: 0.88)
        default: return Box(x: 0.73, y: 0.3, width: 0.46)
        }
    }

    package struct Placement: Equatable {
        /// The top left is 0, 0. Can be bigger than the frame, which cuts off the rest.
        package var camera: CGRect
        /// The part that shows, when there is a crop.
        package var screen: CGRect?
        package var radius: CGFloat = 0
        /// In a stacked layout the images cover these panels and each is clipped to its own panel.
        package var cameraClip: CGRect?
        package var screenClip: CGRect?

        /// What floats.
        package func front(_ mode: Mode) -> CGRect? {
            guard screenClip == nil, let screen else { return nil }
            return mode == .overlay ? screen : mode == .background ? camera : nil
        }
    }

    package func place(in frame: CGSize, camera: CGSize, screen: CGSize?) -> Placement {
        func scaled(_ s: CGSize, _ k: CGFloat) -> CGRect {
            let w = s.width * k, h = s.height * k
            return CGRect(x: (frame.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h)
        }
        func floating(_ s: CGSize) -> CGRect {
            var w = frame.width * CGFloat(min(max(self.box.width, 0.1), 1)), h = w * s.height / s.width
            let k = min(1, frame.height * 0.9 / h)
            w *= k
            h *= k
            let x = min(max(frame.width * CGFloat(self.box.x) - w / 2, 0), frame.width - w)
            let y = min(max(frame.height * CGFloat(self.box.y) - h / 2, 0), frame.height - h)
            return CGRect(x: x, y: y, width: w, height: h)
        }
        // Zoom looks at the middle, or where pan says, and cuts off the rest. The camera's file is as it was.
        func zoomed(_ r: CGRect) -> CGRect {
            guard isZoomed else { return r }
            let k = CGFloat(min(zoom ?? 1, Self.mostZoom)), w = r.width * k, h = r.height * k
            let px = CGFloat(min(max(panX ?? 0, -1), 1)), py = CGFloat(min(max(panY ?? 0, -1), 1))
            return CGRect(x: (frame.width - w) / 2 - px * max(0, w - frame.width) / 2, y: (frame.height - h) / 2 - py * max(0, h - frame.height) / 2, width: w, height: h)
        }
        guard camera.width > 0, camera.height > 0 else { return Placement(camera: CGRect(origin: .zero, size: frame)) }
        let full = zoomed(scaled(camera, max(frame.width / camera.width, frame.height / camera.height)))
        guard let whole = screen, mode != .camera, whole.width > 0, whole.height > 0 else { return Placement(camera: full) }
        let screen = visible(whole).size
        if let stack, frame.height > frame.width {
            let natural = Double(frame.width * screen.height / screen.width / frame.height)
            let fraction = min(max(stack.height ?? natural, Stack.heightRange.lowerBound), Stack.heightRange.upperBound)
            let h = frame.height * fraction
            let screenTop = mode == .overlay
            let screenPanel = CGRect(x: 0, y: screenTop ? 0 : frame.height - h, width: frame.width, height: h)
            let cameraPanel = CGRect(x: 0, y: screenTop ? h : 0, width: frame.width, height: frame.height - h)
            func cover(_ source: CGSize, _ panel: CGRect, _ pan: CGPoint, zoom: CGFloat = 1) -> CGRect {
                let k = max(panel.width / source.width, panel.height / source.height) * zoom
                let w = source.width * k, h = source.height * k
                let x = min(max(pan.x, -1), 1), y = min(max(pan.y, -1), 1)
                return CGRect(x: panel.midX - w / 2 - x * (w - panel.width) / 2,
                              y: panel.midY - h / 2 - y * (h - panel.height) / 2, width: w, height: h)
            }
            let cam = cover(camera, cameraPanel, stack.cameraPan, zoom: CGFloat(min(max(zoom ?? 1, 1), Self.mostZoom)))
            let scr = cover(screen, screenPanel, stack.screenPan)
            return Placement(camera: cam, screen: scr, cameraClip: cameraPanel, screenClip: screenPanel)
        }
        if mode == .overlay {
            let box = floating(screen)
            return Placement(camera: full, screen: box, radius: min(box.width, box.height) * 0.06)
        }
        let fits = min(frame.width / screen.width, frame.height / screen.height), covers = max(frame.width / screen.width, frame.height / screen.height)
        var back = scaled(screen, fill == true ? covers : fits)
        if fill != true, frame.height > frame.width { back.origin.y = min(back.origin.y, frame.height * 0.06) }  // room for the camera below
        let box = floating(camera)
        return Placement(camera: box, screen: back, radius: min(box.width, box.height) * 0.06)
    }
}

/// In the take's document, or `<take>.scene.json`: the frame, and every layout change. The screen is in `<take>.screen.mov`.
package struct SceneFile: Codable, Equatable {
    package struct Change: Codable, Equatable {
        package var at: Double, scene: SceneLayout
        /// A person split the stretch here, so it isn't one with the same layout before it. New in 1.99.23.
        package var starts: Bool?
        /// Presenter mode was on from here to the next change. nil: it wasn't. New in 1.132.
        package var presenter: Bool?

        package init(at: Double, scene: SceneLayout, starts: Bool? = nil, presenter: Bool? = nil) {
            self.at = at
            self.scene = scene
            self.starts = starts
            self.presenter = presenter
        }
    }

    /// A change in the shared source under the pointer, in seconds within this recording file.
    package struct PointerChange: Codable, Equatable {
        package let at: Double
        package let screen: Int?

        package init(at: Double, screen: Int?) {
            self.at = at
            self.screen = screen
        }
    }

    package static let plain = "recorder.scene/1", withCards = "recorder.scene/2"
    package var schema = plain
    package var frame = FrameShape.native
    package var changes: [Change] = []
    /// One layout glides into the next, in the edited video. nil, or false: it cuts, as in every take from before it was there. See `Glide`.
    package var smooth: Bool?
    /// The screens a camera filmed: a desk, a whiteboard. nil: none. See `FilmedScreen`. New in 1.138.
    package var filmed: [FilmedScreen]?
    /// Only changes of shared source. A nil screen marks a transition off the recorded sources.
    package var pointerHistory: [PointerChange]?

    package static func url(for movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("scene.json") }
    /// A take has one for each size of screen it recorded.
    package static func screenURL(for movie: URL, _ source: Int = 0) -> URL {
        movie.deletingPathExtension().appendingPathExtension(source == 0 ? "screen.mov" : "\(source + 1).screen.mov")
    }

    /// The ones there are, in order.
    package static func screenURLs(for movie: URL) -> [URL] {
        var out: [URL] = []
        while true {
            let next = screenURL(for: movie, out.count)
            guard FileManager.default.fileExists(atPath: next.path) else { return out }
            out.append(next)
        }
    }

    /// Which file of a screen plays when, during `r`.
    package func sources(in r: Timeline.Range, of screen: Int = 0) -> [(source: Int, range: Timeline.Range)] {
        var out = [(source: scene(at: r.start).file(of: screen), range: r)]
        for c in changes where c.at > r.start && c.at < r.end {
            let source = c.scene.file(of: screen)
            guard source != out[out.count - 1].source else { continue }
            out[out.count - 1].range.end = c.at
            out.append((source, .init(start: c.at, end: r.end)))
        }
        return out
    }

    /// From `t` on, the screen is another file. Its picture is there from the start of the take, so `t` can be a little early.
    package mutating func use(_ source: Int, crop: CGRect?, of screen: Int = 0, from t: Double) {
        func used(_ scene: SceneLayout) -> SceneLayout {
            var new = scene
            new.use(file: source, of: screen)
            if screen == 0 { new.crop = crop }
            return new
        }
        let now = used(scene(at: t)), mark = presenter(at: t)
        for i in changes.indices where changes[i].at >= t { changes[i].scene = used(changes[i].scene) }
        if changes.last(where: { $0.at <= t })?.scene != now {
            changes.append(.init(at: t, scene: now, presenter: mark))
            changes.sort { $0.at < $1.at }
        }
    }

    package static func load(for movie: URL) -> SceneFile? {
        if Package.of(movie) != nil { return (try? TakeStore.read(movie))?.scene }
        return (try? Data(contentsOf: url(for: movie))).flatMap { try? JSONDecoder().decode(SceneFile.self, from: $0) }
    }

    package func save(for movie: URL) throws {
        if Package.of(movie) != nil { return try TakeStore.update(movie) { $0.scene = self } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: Self.url(for: movie), options: .atomic)
    }

    package func scene(at t: Double) -> SceneLayout { changes.last { $0.at <= t }?.scene ?? changes.first?.scene ?? SceneLayout() }

    /// At most 30 a second, so dragging does not fill the file.
    /// `presenter`: presenter mode is on or off from here. nil: as it was.
    package mutating func add(_ scene: SceneLayout, at t: Double, presenter: Bool? = nil) {
        let mark = presenter.map { $0 ? true : nil } ?? changes.last?.presenter
        if let last = changes.last {
            if last.scene == scene, last.presenter == mark { return }
            if t - last.at < 1.0 / 30, changes.count > 1 || t <= 0 { (changes[changes.count - 1].scene, changes[changes.count - 1].presenter) = (scene, mark); return }
        }
        changes.append(.init(at: t, scene: scene, presenter: mark))
    }

    /// The mark at `t`.
    package func presenter(at t: Double) -> Bool? { changes.last { $0.at <= t }?.presenter ?? changes.first?.presenter }

    /// Where presenter mode was on, in a recording `length` long.
    package func presented(in length: Double) -> [Timeline.Range] {
        let sorted = changes.sorted { $0.at < $1.at }
        var out: [Timeline.Range] = []
        for (i, c) in sorted.enumerated() where c.presenter == true {
            let start = i == 0 ? 0 : min(max(c.at, 0), length), end = i + 1 < sorted.count ? min(max(sorted[i + 1].at, 0), length) : length
            guard end > start else { continue }
            if let last = out.last, start - last.end < 0.001 { out[out.count - 1].end = end } else { out.append(.init(start: start, end: end)) }
        }
        return out
    }

    /// Where `source` shows during `r`.
    package func ranges(with source: CardSource, in r: Timeline.Range) -> [Timeline.Range] {
        let points = [r.start] + changes.map(\.at).filter { $0 > r.start && $0 < r.end }.sorted() + [r.end]
        var out: [Timeline.Range] = []
        for (a, b) in zip(points, points.dropFirst()) where b > a && scene(at: a).shows(source) {
            if out.last?.end == a { out[out.count - 1].end = b } else { out.append(.init(start: a, end: b)) }
        }
        return out
    }

    /// One stretch with one layout.
    package struct Shown: Equatable {
        package var range: Timeline.Range
        package var scene: SceneLayout

        package init(range: Timeline.Range, scene: SceneLayout) {
            self.range = range
            self.scene = scene
        }
    }

    /// Every stretch that isn't only the first camera. Moving something around does not divide it, a split by hand does.
    package func shown(in length: Double) -> [Shown] {
        var out: [Shown] = []
        let sorted = changes.sorted { $0.at < $1.at }
        for (i, c) in sorted.enumerated() {
            let start = i == 0 ? 0 : min(max(c.at, 0), length), end = i + 1 < sorted.count ? min(max(sorted[i + 1].at, 0), length) : length
            guard !c.scene.isJustMe, end > start else { continue }
            if let last = out.last, last.range.end == start, last.scene.look == c.scene.look, c.starts != true {
                out[out.count - 1].range.end = end
            } else {
                out.append(.init(range: .init(start: start, end: end), scene: c.scene))
            }
        }
        return out
    }

    /// Shows `scene` from `start` to `end`, and what was there before after that.
    package mutating func put(_ scene: SceneLayout, from start: Double, to end: Double) {
        guard end > start else { return }
        let after = self.scene(at: end), split = changes.last { $0.at > start && $0.at <= end }?.starts
        let mark = presenter(at: start), later = presenter(at: end)
        if changes.isEmpty || changes[0].at > 0 { changes.insert(.init(at: 0, scene: changes.first?.scene ?? SceneLayout(), presenter: changes.first?.presenter), at: 0) }
        changes.removeAll { $0.at >= start && $0.at <= end }
        changes += [.init(at: start, scene: scene, presenter: mark), .init(at: end, scene: after, starts: split, presenter: later)]
        changes.sort { $0.at < $1.at }
    }

    /// Moves one end of a stretch. What it gives up shows only the camera.
    package mutating func move(_ part: Shown, start: Bool, to t: Double, in length: Double) {
        let r = part.range
        let off = part.scene.inMode(.camera, frame)
        if start {
            let t = min(max(t, 0), r.end - 0.2)
            if t < r.start {
                // The split moves along.
                let split = changes.first { $0.at == r.start }?.starts
                put(scene(at: r.start), from: t, to: r.start)
                for i in changes.indices where changes[i].at == t || changes[i].at == r.start { changes[i].starts = changes[i].at == t ? split : nil }
            } else { put(off, from: r.start, to: t) }
        } else {
            let t = min(max(t, r.start + 0.2), length)
            if t > r.end {
                let split = changes.first { $0.at == r.end }?.starts
                put(scene(at: max(r.start, r.end - 0.0001)), from: r.end, to: t)
                for i in changes.indices where changes[i].at == t { changes[i].starts = changes[i].starts ?? split }
            } else { put(off, from: t, to: r.end) }
        }
    }

    /// Every layout in the stretch becomes this one.
    package mutating func set(_ mode: SceneLayout.Mode, in part: Shown) {
        change(part) { [frame] in $0.inMode(mode, frame) }
    }

    /// Changes every layout in the stretch.
    package mutating func change(_ part: Shown, _ body: (SceneLayout) -> SceneLayout) {
        for i in changes.indices where changes[i].scene.look == part.scene.look {
            let at = i == 0 ? 0 : changes[i].at
            guard at >= part.range.start - 0.0001, at < part.range.end else { continue }
            changes[i].scene = body(changes[i].scene)
        }
    }

    /// The stretch at `t` that has one layout, also where only the first camera shows.
    package func stretch(at t: Double, in length: Double) -> Shown {
        let all = changes.sorted { $0.at < $1.at }
        guard !all.isEmpty else { return .init(range: .init(start: 0, end: length), scene: SceneLayout()) }
        let at = all.lastIndex { $0.at <= t } ?? 0
        var a = at, b = at
        while a > 0, all[a].starts != true, all[a - 1].scene.look == all[a].scene.look { a -= 1 }
        while b + 1 < all.count, all[b + 1].starts != true, all[b + 1].scene.look == all[b].scene.look { b += 1 }
        return .init(range: .init(start: a == 0 ? 0 : all[a].at, end: b + 1 < all.count ? min(all[b + 1].at, length) : length), scene: all[at].scene)
    }

    /// Changes every layout in `r`, which begins and ends where one does.
    package mutating func change(in r: Timeline.Range, _ body: (SceneLayout) -> SceneLayout) {
        if changes.isEmpty { changes = [.init(at: 0, scene: SceneLayout())] }
        changes.sort { $0.at < $1.at }
        for i in changes.indices {
            let at = i == 0 ? 0 : changes[i].at
            if at >= r.start - 0.0001, at < r.end - 0.0001 { changes[i].scene = body(changes[i].scene) }
        }
    }

    /// The least there is on each side of a split.
    package static let leastPart = 0.2

    package func canSplit(at t: Double, in length: Double) -> Bool {
        let r = stretch(at: t, in: length).range
        return t - r.start >= Self.leastPart && r.end - t >= Self.leastPart
    }

    /// What is after `t` can be laid out on its own. The picture stays the same.
    package mutating func split(at t: Double, in length: Double) {
        guard canSplit(at: t, in: length) else { return }
        let now = scene(at: t), mark = presenter(at: t)
        if changes.isEmpty || changes[0].at > 0 { changes.insert(.init(at: 0, scene: changes.first?.scene ?? now, presenter: changes.first?.presenter), at: 0) }
        changes.removeAll { abs($0.at - t) < 0.0001 }
        changes.append(.init(at: t, scene: now, starts: true, presenter: mark))
        changes.sort { $0.at < $1.at }
    }

    /// Whether the stretch at `t` was split from the one before it.
    package func isSplit(at t: Double, in length: Double) -> Bool {
        let start = stretch(at: t, in: length).range.start
        return start > 0 && changes.contains { $0.at == start && $0.starts == true }
    }

    /// Takes the split away. The stretch gets the layout before it.
    package mutating func join(at t: Double, in length: Double) {
        guard isSplit(at: t, in: length) else { return }
        let r = stretch(at: t, in: length).range, before = scene(at: r.start - 0.0001)
        change(in: r) { $0.laidOut(as: before) }
        for i in changes.indices where changes[i].at == r.start { changes[i].starts = nil }
    }

    /// Nothing worth keeping.
    package var isPlain: Bool { frame == .native && changes.allSatisfy { $0.scene.isJustMe && !$0.scene.isZoomed && !$0.scene.isPlaced } }

    package init(schema: String = plain, frame: FrameShape = FrameShape.native, changes: [Change] = [], smooth: Bool? = nil, filmed: [FilmedScreen]? = nil) {
        self.smooth = smooth
        self.filmed = filmed
        self.schema = schema
        self.frame = frame
        self.changes = changes
    }

    private enum CodingKeys: String, CodingKey { case schema, frame, changes, smooth, filmed, pointerHistory }

    /// The new number only where there are cards, so nothing else in a folder looks new to an older version.
    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(changes.contains { $0.scene.arrangement != nil || $0.scene.cards != nil } ? Self.withCards : schema == Self.withCards ? Self.plain : schema, forKey: .schema)
        try c.encode(frame, forKey: .frame)
        try c.encode(changes, forKey: .changes)
        try c.encodeIfPresent(smooth, forKey: .smooth)
        try c.encodeIfPresent(filmed, forKey: .filmed)
        try c.encodeIfPresent(pointerHistory, forKey: .pointerHistory)
    }
}
