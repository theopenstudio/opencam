import AVFoundation
import CoreText
import Document
import Editing
import Foundation
import Render

/// A folder with the finished video, and what an agent needs to add to it: the notes and what is said, in the finished video's time.
package struct FinishedPackage {
    /// transcript.json: in a finished video's folder, only the words that still play. In a raw package, every word.
    package struct WordList: Codable, Equatable {
        package struct Item: Codable, Equatable {
            var text: String
            var start: Double, end: Double
            /// Who said it, by name.
            var speaker: String? = nil
            /// Raw packages only: it was cut.
            var cut: Bool? = nil
        }

        var schema = "freethecam.transcript/1"
        var take: String
        var words: [Item]
    }

    package var name: String, title: String
    /// The title the person gave the take, for the folder's name. nil: none.
    package var fileTitle: String?
    package var timeline: Timeline
    package var pieces: [Timeline.Piece]
    /// Everything said, in the order it plays. nil: no transcript.
    package var words: [Word]?
    package var notes: [(note: Note, start: Double, end: Double)]
    /// About editing the whole video. "" when there is none.
    package var general: String
    /// The tags' names and meanings now.
    package var kit: NoteKit
    /// Your name, the speaker of your own words.
    package var host = Speaker.you

    package init(name: String, title: String, timeline: Timeline, pieces: [Timeline.Piece], words: [Word]?, notes: [(note: Note, start: Double, end: Double)], general: String = "", kit: NoteKit = .standard, fileTitle: String? = nil) {
        self.general = general
        self.kit = kit
        self.fileTitle = fileTitle
        self.name = name
        self.title = title
        self.timeline = timeline
        self.pieces = pieces
        self.words = words
        self.notes = notes
    }

    // MARK: What is in it

    /// The words that play, with their times in the finished video, in the order they play.
    package var spoken: [WordList.Item] {
        func r(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        let isCut = timeline.wordCuts()
        let names = timeline.speakers(host: host)
        let played = (words ?? []).filter { !isCut($0) }.map { w -> (at: Double, item: WordList.Item) in
            let start = timeline.output(of: w, pieces)
            return (start, .init(text: w.text, start: r(start), end: r(start + max(0, w.end - w.start)), speaker: w.who.map { names[$0] ?? Guest.unnamed } ?? host))
        }
        return played.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element.item)
    }

    /// A time on each line, at the end of a sentence, a pause, or a long run of words.
    package static func readable(_ words: [WordList.Item]) -> String {
        var lines: [String] = [], line = "", from = 0.0, count = 0, last: WordList.Item?
        // With more than one person, each line says who.
        let many = Set(words.compactMap(\.speaker)).count > 1
        func flush() {
            guard !line.isEmpty else { return }
            let s = Int(from)
            lines.append(String(format: "%02d:%02d  ", s / 60, s % 60) + (many ? (last?.speaker).map { "\($0): " } ?? "" : "") + line)
            line = ""
            count = 0
        }
        for w in words {
            if let l = last, w.start - l.end > 0.8 || l.speaker != w.speaker || count >= 30 || ".?!".contains(l.text.last ?? " ") { flush() }
            if line.isEmpty { from = w.start } else { line += " " }
            line += w.text
            count += 1
            last = w
        }
        flush()
        return lines.isEmpty ? "" : lines.joined(separator: "\n\n") + "\n"
    }

    /// Where on the picture, in words.
    package static func place(_ n: Note) -> String {
        func part(_ c: Double, _ low: String, _ middle: String, _ high: String) -> String { c < 1.0 / 3 ? low : c > 2.0 / 3 ? high : middle }
        let across = part(n.x + n.width / 2, "left", "middle", "right"), down = part(n.y + n.height / 2, "top", "middle", "bottom")
        let where_ = across == "middle" && down == "middle" ? "middle" : [down == "middle" ? nil : down, across == "middle" ? nil : across].compactMap { $0 }.joined(separator: " ")
        func r(_ x: Double) -> String { String(format: "%.2f", x) }
        return "\(where_) (x \(r(n.x)), y \(r(n.y)), width \(r(n.width)), height \(r(n.height)), as shares of the frame from its top left)"
    }

    /// One row for each note, with the times of the finished video. `stills`: the numbers that have a picture in the folder.
    static func notesText(title: String, _ notes: [(note: Note, start: Double, end: Double)], general: String = "", kit: NoteKit = .standard, stills: Set<Int> = []) -> String {
        // The shot list is the shared one, so whatever it says to everyone who edits is said here too.
        var out = RawPackage.shotList(title: title, notes, general: general, kit: kit, stills: stills)
        if notes.isEmpty { return out }
        out += "\n## Where each note goes\n\nTimes are in this finished video, in minutes:seconds. A still is a picture of this video at the note's start, with the note's box outlined. Its cell is empty if it could not be made.\n\n"
        out += "| # | From | To | Tag | Placement | Link | Still | Note | Where on the picture |\n|---|---|---|---|---|---|---|---|---|\n"
        for (i, n) in notes.enumerated() {
            out += "| \(i + 1) | \(RawPackage.clock(n.start)) | \(RawPackage.clock(n.end)) | \(n.note.tag.map { RawPackage.cell(kit.name($0.rawValue)) } ?? "") | \(Note.Placement.words(n.note.placement)) | \(n.note.link.map(RawPackage.cell) ?? "") | \(stills.contains(i + 1) ? RawPackage.stillPath(i + 1) : "") | \(RawPackage.cell(n.note.text)) | \(place(n.note)) |\n"
        }
        return out
    }

    /// notes.md. nil: there are none.
    package var notesFile: String? { notesFile(stills: []) }

    func notesFile(stills: Set<Int>) -> String? {
        notes.isEmpty && general.isEmpty ? nil : Self.notesText(title: title, notes, general: general, kit: kit, stills: stills)
    }

    // MARK: Stills

    /// A picture of the finished video at the start of each note, with the note's box outlined, in `folder`, as `note-01.png` and so on.
    /// One at a time, off the caller's thread. One that can't be made is skipped. Gives the numbers that were made, from 1, in the order of the notes.
    package func makeStills(of video: URL, into folder: URL) async -> Set<Int> {
        guard !notes.isEmpty else { return [] }
        let notes = notes
        let work = Task.detached(priority: .utility) { await Self.stills(of: video, notes, into: folder) }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    private static func stills(of video: URL, _ notes: [(note: Note, start: Double, end: Double)], into folder: URL) async -> Set<Int> {
        let asset = AVURLAsset(url: video)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 else { return [] }
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return [] }
        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 1920, height: 1920)
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        var made: Set<Int> = []
        for (i, n) in notes.enumerated() {
            if Task.isCancelled { break }
            // Nothing is drawn at the very end.
            let at = min(max(n.start, 0), max(0, duration - 0.05))
            guard let frame = try? await maker.image(at: CMTime(seconds: at, preferredTimescale: 600)).image,
                  let drawn = outlined(frame, n.note, number: i + 1), let png = pngData(drawn),
                  (try? png.write(to: folder.appendingPathComponent(String(format: "note-%02d.png", i + 1)), options: .atomic)) != nil else { continue }
            made.insert(i + 1)
        }
        return made
    }

    /// The picture with the note's box drawn on it, and its number at the box's corner.
    static func outlined(_ image: CGImage, _ note: Note, number: Int) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let fw = Double(w), fh = Double(h), line = max(3, fw / 320)
        // Shares of the frame from its top left.
        let box = CGRect(x: note.x * fw, y: fh - (note.y + note.height) * fh, width: note.width * fw, height: note.height * fh)
        c.setLineJoin(.round)
        c.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.9))
        c.setLineWidth(line * 2)
        c.stroke(box)
        c.setStrokeColor(CGColor(red: 1, green: 0.85, blue: 0, alpha: 1))
        c.setLineWidth(line)
        c.stroke(box)
        // The number, on a small badge at the top left of the box, inside the picture.
        let size = max(14, fw / 45)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let text = CFAttributedStringCreateMutable(nil, 0)!
        CFAttributedStringReplaceString(text, CFRangeMake(0, 0), "\(number)" as CFString)
        CFAttributedStringSetAttribute(text, CFRangeMake(0, CFAttributedStringGetLength(text)), kCTFontAttributeName, font)
        CFAttributedStringSetAttribute(text, CFRangeMake(0, CFAttributedStringGetLength(text)), kCTForegroundColorAttributeName, CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        let words = CTLineCreateWithAttributedString(text), width = CTLineGetBoundsWithOptions(words, []).width
        let badge = CGRect(x: min(max(box.minX, 0), fw - width - size * 0.8), y: min(max(box.maxY - size * 1.4, 0), fh - size * 1.4), width: width + size * 0.8, height: size * 1.4)
        c.setFillColor(CGColor(red: 1, green: 0.85, blue: 0, alpha: 1))
        c.fill(badge)
        c.textPosition = CGPoint(x: badge.minX + size * 0.4, y: badge.minY + size * 0.35)
        CTLineDraw(words, c)
        return c.makeImage()
    }

    private static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }

    // MARK: Writing

    /// The next name nobody has used.
    static func folder(_ name: String, title: String?, in place: URL) -> URL {
        var n = ExportName.next("\(name)_for-claude_v", in: place)
        while true {
            let url = place.appendingPathComponent("\(name)_for-claude_v\(n)\(ExportName.suffix(title, take: name))", isDirectory: true)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    /// A hidden folder for the video to be made in. It becomes the package, or is thrown away.
    package static func makeWork(in place: URL) throws -> URL {
        let work = place.appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        return work
    }

    /// What was made for nothing: only ever a folder made by `makeWork`.
    package static func discard(_ work: URL) {
        guard work.lastPathComponent.hasPrefix(".") else { return }
        try? FileManager.default.removeItem(at: work)
    }

    /// Adds the notes and the words to `work`, which has the video in it, and gives it its name. A folder that is there is never touched.
    package func finish(_ work: URL, in place: URL) throws -> URL {
        let fm = FileManager.default
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            // Only the pictures that are really there are named, whatever happened while they were made.
            let stills = Set(notes.indices.map { $0 + 1 }.filter { fm.fileExists(atPath: work.appendingPathComponent(RawPackage.stillPath($0)).path) })
            if stills.isEmpty { try? fm.removeItem(at: work.appendingPathComponent("stills", isDirectory: true)) }
            if let text = notesFile(stills: stills) {
                try encoder.encode(RawPackage.noteList(take: name, notes, general: general, kit: kit, stills: stills)).write(to: work.appendingPathComponent("notes.json"))
                try Data(text.utf8).write(to: work.appendingPathComponent("notes.md"))
            }
            let said = spoken
            if !said.isEmpty {
                try encoder.encode(WordList(take: name, words: said)).write(to: work.appendingPathComponent("transcript.json"))
                try Data(Self.readable(said).utf8).write(to: work.appendingPathComponent("transcript.txt"))
            }
            let target = Self.folder(name, title: fileTitle, in: place)
            try fm.moveItem(at: work, to: target)  // refuses a name that is taken
            return target
        } catch {
            Self.discard(work)
            throw error
        }
    }
}

extension EditMedia {
    /// The finished video's notes and words, to go with it.
    package func finished(_ t: Timeline, name: String, title: String, fileTitle: String? = nil, words: [Word]?, kit: NoteKit = .standard, host: String = Speaker.you) -> FinishedPackage {
        var out = FinishedPackage(name: name, title: title, timeline: t, pieces: pieces(t), words: words, notes: t.placedNotes(in: length, files: Set(fills.keys), minimum: kit.minimumNoteLength), general: kit.exportedGeneral(t), kit: kit, fileTitle: fileTitle)
        out.host = host
        return out
    }
}
