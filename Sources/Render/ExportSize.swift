import CoreGraphics
import Document
import Foundation

/// How big the finished video is. The picture is drawn at that size from the recordings themselves, and always keeps the frame's shape.
package enum ExportSize: String, CaseIterable, Identifiable, Sendable {
    /// What the camera, or the frame expansion, gives. Exactly as before there was a choice.
    case camera
    case hd, uhd
    package var id: String { rawValue }

    package var label: String {
        switch self {
        case .camera: return "Same as camera"
        case .hd: return "1080p"
        case .uhd: return "4K"
        }
    }

    /// The video's pixels, for a picture that is `frame` by itself: as big as fits in 1920 x 1080 or 3840 x 2160, lying or standing.
    package func size(of frame: CGSize) -> CGSize {
        guard self != .camera, frame.width > 0, frame.height > 0 else { return frame }
        let short = self == .hd ? 1080.0 : 2160, k = min(short / min(frame.width, frame.height), short * 16 / 9 / max(frame.width, frame.height))
        return CGSize(width: max(2, (frame.width * k / 2).rounded() * 2), height: max(2, (frame.height * k / 2).rounded() * 2))
    }

    // MARK: What was picked

    package static let key = "exportSize"
    package static func saved(_ defaults: UserDefaults) -> ExportSize { defaults.string(forKey: key).flatMap(ExportSize.init) ?? .camera }
    package func save(_ defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}

/// What there is to gain from each size, in one take with its edit.
package struct SizeGain: Equatable {
    /// How many times as much detail shows as at the camera's size, where it gains the most: of the screen, and of anything else. 1: nothing more.
    package var screen: [ExportSize: Double] = [:], other: [ExportSize: Double] = [:]
    /// The camera's own size, or the frame expansion's.
    package var frame = CGSize.zero
    /// The screen has more pixels than the whole frame.
    package var screenIsSharper = false
    /// Something is only here as a light copy, so what its original has isn't known.
    package var unsure = false

    static let least = 1.1

    /// The smallest size that shows what there is. nil: nothing has more to show.
    package var best: ExportSize? {
        for gain in [screen, other] {
            guard let most = gain[.uhd], most > Self.least else { continue }
            return (gain[.hd] ?? 1) > most * 0.97 ? .hd : .uhd
        }
        return nil
    }

    package var helpsScreen: Bool { (screen[.uhd] ?? 1) > Self.least }

    /// One plain line for the person. nil: there is nothing to say.
    package var line: String? {
        if let best {
            let why = !helpsScreen ? "Part of your picture is sharper than your camera's size shows. \(best.label) keeps its detail."
                : screenIsSharper ? "Your screen is sharper than your camera. \(best.label) keeps its text sharper."
                : "Your screen shows smaller than it was recorded. \(best.label) keeps its text sharper."
            return why
        }
        if unsure { return nil }
        let bigger = ExportSize.allCases.filter { $0.size(of: frame).width > frame.width * 1.01 }.map(\.label)
        return bigger.isEmpty ? nil : "Nothing in this take has more detail. \(bigger.joined(separator: " and ")) only make\(bigger.count == 1 ? "s" : "") the file bigger."
    }
}

package extension EditMedia {
    /// The finished video's size.
    func videoSize(_ t: Timeline, _ size: ExportSize) -> CGSize { size.size(of: frameSize(t)) }

    /// Compares what was recorded with how big it shows, for everything in the edit.
    func sizeGain(_ t: Timeline) -> SizeGain {
        let frame = frameSize(t), room = room(t), tall = frame.height > frame.width
        var out = SizeGain(frame: frame)
        guard hasPicture, t.pictureOn, frame.width > 0, frame.height > 0 else { return out }
        /// `real`: its own pixels across. `drawn`: how many it gets at a size.
        func add(_ isScreen: Bool, _ real: Double, _ drawn: (ExportSize) -> Double) {
            guard real > 0, drawn(.camera) > 0 else { return }
            let now = min(real, drawn(.camera))
            for s in ExportSize.allCases {
                let gain = min(real, drawn(s)) / now
                if isScreen { out.screen[s] = max(out.screen[s] ?? 0, gain) } else { out.other[s] = max(out.other[s] ?? 0, gain) }
            }
        }
        func up(_ s: ExportSize) -> Double { s.size(of: frame).width / frame.width }
        func compare(_ scene: SceneLayout, _ camera: CGSize, _ screens: [CardSource: CGSize], second: Bool) {
            let sizes = screens.merging([.me: camera]) { $1 }
            func real(_ s: CardSource) -> Double {
                guard let whole = sizes[s] else { return 0 }
                return s.isScreen ? scene.visible(whole, of: s).width : whole.width
            }
            if let look = room, !second, scene.takesRoom(tall: tall) {
                // The take's own picture is made first, at the camera's size, and put in the room. At a chosen size it is made as big as it shows.
                let kept = look.shape(of: camera), k = SceneCompositor.roomTarget(camera: kept, place: look.place, size: frame).width / max(kept.width, 1)
                for p in scene.places(in: camera, size: { sizes[$0] }) { add(p.source.isScreen, real(p.source)) { p.picture.width * ($0 == .camera ? min(1, k) : k * up($0)) } }
            } else {
                for p in scene.places(in: frame, size: { sizes[$0] }) { add(p.source.isScreen, real(p.source)) { p.picture.width * up($0) } }
            }
            // The biggest screen that shows. With one screen, that is it.
            for (source, screen) in screens where scene.shows(source) || screens.count == 1 && scene.shownCards.contains(where: \.isScreen) {
                out.screenIsSharper = out.screenIsSharper || max(screen.width, screen.height) > max(frame.width, frame.height) * 1.05
            }
        }
        for piece in pieces(t) {
            let from = piece.fill.flatMap { fills[$0.file] } ?? self
            for case let (from?, r) in (piece.fill?.parts ?? [piece.span]).flatMap({ from.files(in: $0) }) {
                let plan = from.layouts(t), scenes = [plan.scene(at: r.start)] + plan.changes.filter { $0.at > r.start && $0.at < r.end }.map(\.scene)
                for shot in shots(t, of: from, in: r) where shot.media.hasPicture {
                    if shot.media.isSmall { out.unsure = true; continue }
                    let turned = shot.media.size.applying(shot.media.transform), camera = CGSize(width: abs(turned.width), height: abs(turned.height))
                    let second = shot.media.isFootage || t.angles?[from.movie.lastPathComponent]?.contains { $0.file == shot.media.movie.lastPathComponent } == true
                    for scene in scenes {
                        let screens = (0...from.monitors.count).compactMap { n in from.file(of: n, in: scene).map { (CardSource.screen(n), plan.filmed(n)?.size(of: $0.size) ?? $0.size) } }
                        compare(scene, camera, Dictionary(screens) { $1 }, second: second)
                    }
                }
            }
        }
        for run in t.layerRuns(pieces(t)) where ![.zoom, .transition, .caption, .sound].contains(run.layer.kind) {
            guard let media = layerMedia(run.layer), let size = media.size, size.width > 0, size.height > 0 else { continue }
            if media.isSmall { out.unsure = true; continue }
            let box = run.layer.box, kx = box.width * frame.width / size.width, ky = box.height * frame.height / size.height, k = run.layer.kind == .broll ? max(kx, ky) : min(kx, ky)
            add(false, size.width) { size.width * k * up($0) }
        }
        return out
    }
}
