import Document
import Foundation
import Render

/// A second camera: its file is kept beside the first, and what is chosen is only a list of times.
extension EditorModel {
    var hasSecondCamera: Bool { timeline.hasSecondCamera }
    /// There is an Angle row. A screen recording has none: there the Layout row says when your face shows.
    var hasAngles: Bool { hasSecondCamera && !take.ofScreen }

    func removeSecondCamera() {
        change("Remove Second Camera") {
            layOutWithoutSecondCamera(&$0)
            $0.removeSecondCamera()
        }
        Task { await loadPictures() }
    }

    /// Camera 1 or 2 for the selected part, or from the playhead until the next switch. One undo step.
    func switchCamera(_ camera: Int, in section: Timeline.Section? = nil) {
        guard hasSecondCamera, let media, let runs = cameraRuns(camera, section ?? selectedSection, media) else { return }
        let before = timeline
        change(camera == 2 ? "Camera 2" : "Camera 1") { t in for r in runs { t.setCamera(camera, r.file, in: r.range, length: r.length) } }
        if timeline != before { Task { await loadPictures() } }
    }

    func cameraRuns(_ camera: Int, _ section: Timeline.Section?, _ media: EditMedia) -> [(file: String, range: Timeline.Range, length: Double)]? {
        var out: [(file: String, range: Timeline.Range, length: Double)] = []
        func add(_ host: EditMedia, _ r: Timeline.Range) {
            for p in host.files(in: r) { if let m = p.media { out.append((m.movie.lastPathComponent, p.range, m.ownLength)) } }
        }
        switch section {
        case let .clip(r)?: add(media, r)
        case let .part(id)?:
            // A part that was put in plays its source's time, so it follows that recording's cameras.
            guard let fill = timeline.cuts.first(where: { $0.id == id })?.fill, let host = fill.isHere ? media : media.fills[fill.file] else { return nil }
            for p in fill.parts { add(host, p) }
        case nil:
            guard let place = media.files(in: .init(start: head.recorded, end: head.recorded + 0.01)).first, let m = place.media else { return nil }
            let file = m.movie.lastPathComponent
            guard let r = timeline.switchRun(camera, file, from: place.range.start, length: m.ownLength) else { return nil }
            out = [(file, r, m.ownLength)]
        }
        return out.isEmpty ? nil : out
    }

    /// Where camera 2 plays, in the take's time, for the Angle lane.
    var secondCameraSpans: [Timeline.Range] {
        guard let media, hasSecondCamera else { return [] }
        var at = 0.0, out: [Timeline.Range] = []
        for part in media.files(in: .init(start: 0, end: length)) {
            defer { at += part.range.length }
            guard let file = part.media?.movie.lastPathComponent, timeline.angles?[file]?.isEmpty == false else { continue }
            for r in timeline.angleRanges?[file] ?? [] {
                let a = max(r.start, part.range.start), b = min(r.end, part.range.end)
                if b > a { out.append(.init(start: at + a - part.range.start, end: at + b - part.range.start)) }
            }
        }
        return out
    }
}
