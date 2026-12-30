import CoreMedia
import Document
import Editing
import Foundation
import Render

/// A folder with everything recorded for a take, and its edit in formats other editing programs open.
package struct RawPackage {
    /// One stretch of the edited video. Seconds.
    package struct Part: Codable, Equatable {
        var video: String, audio: String?, screen: String?
        /// In those files.
        var start: Double, end: Double
        /// In the edited video.
        var at: Double
        /// Where the voice plays, in the files. The rest is silenced.
        var heard: [Timeline.Range]
        /// Another camera's picture or sound, lined up: its times are this much later.
        var videoShift: Double?, audioShift: Double?
        /// Camera 2, where it shows beside the first camera.
        var camera2: String?, camera2Shift: Double?
        /// The other people, where they are heard or seen. New in 1.100.
        var guests: [GuestPart]?
        /// The monitors recorded beside the screen: the file of the second one, of the third, and so on. null: it has none here.
        var monitors: [String?]?
    }

    /// Another person during a part. Times in their files are this much later.
    package struct GuestPart: Codable, Equatable {
        var id: String, name: String
        var audio: String?, audioShift: Double?
        /// Where their voice plays, in the recording's time, like `heard`.
        var heard: [Timeline.Range] = []
        var video: String?, videoShift: Double?
    }

    package struct CutList: Codable {
        var schema = "freethecam.cuts/1"
        var take: String
        var fps: Double
        var width: Int, height: Int
        var parts: [Part]
        var edit: Timeline
    }

    /// notes.json. Times are in the edited video, and x, y, w and h are shares of the frame from its top left.
    package struct NoteList: Codable {
        package struct Item: Codable, Equatable {
            /// From 1, in the order of the list. The same number is in the still's name.
            var number: Int
            var text: String, tag: String?
            /// A web address: the article or photo to show. Left out when there is none.
            var link: String?
            /// In words: Full screen, Beside me, On me or You decide.
            var placement: String
            /// A picture of the finished video at the note's start with its box outlined, in the folder that has this file. Only in a finished video's folder, and left out when it could not be made.
            var still: String?
            var start: Double, end: Double
            var x: Double, y: Double, w: Double, h: Double
        }

        /// What a tag the notes use means. The words are the person's, so they are here too.
        package struct TagItem: Codable, Equatable {
            var id: String, name: String, meaning: String
        }

        var schema = "freethecam.notes/1"
        var take: String
        /// About editing the whole video. "" when there is none.
        var general = ""
        /// The tags the notes use.
        var tags: [TagItem] = []
        /// What the placements the notes use mean. `id` is full, beside, on or none.
        var placements: [TagItem] = []
        var notes: [Item]
    }

    /// color.json. What the cameras' color is, for a program that grades. The cameras' own files are never graded.
    struct ColorList: Codable {
        struct Item: Codable { var start: Double, end: Double, grade: Grade }
        var schema = "freethecam.color/1"
        var take: String
        var camera1: Grade?, camera2: Grade?
        /// Parts with a color of their own, by the recording's file name, in that recording's seconds.
        var parts: [String: [Item]]?
        /// Cubes written beside it, as 33 point .cube files of the color above.
        var cubes: [String: String]
    }

    package struct Source: Equatable {
        var file: String
        var url: URL
        var length: Double
        var width = 0, height = 0
        var hasSound = false
    }

    package var name: String, title: String
    var fps: Double
    var size: CGSize
    var videos: [Source], audios: [Source], screens: [Source]
    var parts: [Part]
    var edit: Timeline
    /// With cut words in brackets. nil: not made yet.
    var transcript: String?
    /// The same words as data, each with its speaker.
    var spoken: [FinishedPackage.WordList.Item] = []
    var missing: [String] = []
    /// Written on the picture for whoever edits it, in the edited video's time. Never in a render.
    var notes: [(note: Note, start: Double, end: Double)] = []
    /// Free text about editing the whole video, as exported: none when blank, or when it is the untouched starter.
    var general = ""
    /// The tags' names and meanings now.
    var kit = NoteKit.standard
    /// The title the person gave the take, for the folder's name. nil: none.
    package var fileTitle: String?
    /// Where the pointer was in each recording that has it. See `PointerTrack`.
    var pointers: [URL] = []
    /// What was written in the call's chat during each recording that has it. See `ChatTrack`.
    var chats: [(file: URL, track: ChatTrack)] = []
    /// Keys are covered in the finished video. These files are raw, so the readme says they show.
    var coveredKeys = false
    package var hasTranscript: Bool { transcript != nil }

    // MARK: Writing

    /// The next name nobody has used.
    static func folder(_ name: String, title: String?, in place: URL) -> URL {
        var n = ExportName.next("\(name)_raw_v", in: place)
        while true {
            let url = place.appendingPathComponent("\(name)_raw_v\(n)\(ExportName.suffix(title, take: name))", isDirectory: true)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    package func write(in place: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: place, withIntermediateDirectories: true)
        let work = place.appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
        do {
            for (folder, files) in [("Video", videos), ("Screen", screens), ("Audio", audios)] where !files.isEmpty {
                let to = work.appendingPathComponent(folder)
                try fm.createDirectory(at: to, withIntermediateDirectories: true)
                for f in files {  // takes no space on the same disk, until one of them changes
                    try Task.checkCancellation()
                    try fm.copyItem(at: f.url, to: to.appendingPathComponent(f.file))
                }
            }
            if !pointers.isEmpty {
                let to = work.appendingPathComponent("Pointer")
                try fm.createDirectory(at: to, withIntermediateDirectories: true)
                for file in pointers { try fm.copyItem(at: file, to: to.appendingPathComponent(file.lastPathComponent)) }
            }
            if !chats.isEmpty {
                let to = work.appendingPathComponent("Chat")
                try fm.createDirectory(at: to, withIntermediateDirectories: true)
                // The package goes to other people, so what was only between two stays here.
                for (file, track) in chats { try track.write(to: to.appendingPathComponent(file.lastPathComponent)) }
            }
            let target = Self.folder(name, title: fileTitle, in: place)
            let saved = edit.room.flatMap { Rooms.find($0.id) }
            let room = saved.map { copyRoom($0, into: work) } ?? (copied: [], failed: [])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let list = CutList(take: name, fps: fps, width: Int(size.width), height: Int(size.height), parts: parts, edit: edit)
            try encoder.encode(list).write(to: work.appendingPathComponent("cuts.json"))
            for (file, text) in [("edit.fcpxml", fcpxml()), ("edit-premiere.xml", premiere(in: target)), ("edit.edl", edl()), ("README.txt", readme(roomCopied: room.copied, roomFailed: room.failed))] {
                try Data(text.utf8).write(to: work.appendingPathComponent(file))
            }
            if !notes.isEmpty || !general.isEmpty {
                let list = Self.noteList(take: name, notes, general: general, kit: kit)
                try encoder.encode(list).write(to: work.appendingPathComponent("notes.json"))
                try Data(shotList().utf8).write(to: work.appendingPathComponent("shot-list.md"))
            }
            if edit.hasColor { try writeColor(in: work, encoder) }
            // A sound needs Remove noise: without Clean the voice was as recorded, so there is nothing to say.
            if let sound = edit.clean ? edit.sound : nil { try writeSound(sound, in: work, encoder) }
            if let transcript { try Data(transcript.utf8).write(to: work.appendingPathComponent("transcript.txt")) }
            if !spoken.isEmpty { try encoder.encode(FinishedPackage.WordList(take: name, words: spoken)).write(to: work.appendingPathComponent("transcript.json")) }
            try fm.moveItem(at: work, to: target)  // refuses a name that is taken
            return target
        } catch {
            try? fm.removeItem(at: work)
            throw error
        }
    }

    // MARK: Room

    /// The room's own files, so the room can be used again outside the app. A take with no room, or whose room folder is gone, simply has no `room/` folder.
    /// What landed in `room/` and what did not. A failed file never stops the export, and an empty `room/` is not left behind.
    func copyRoom(_ saved: Rooms.Saved, into work: URL) -> (copied: [String], failed: [String]) {
        let fm = FileManager.default
        let to = work.appendingPathComponent("room", isDirectory: true)
        guard (try? fm.createDirectory(at: to, withIntermediateDirectories: true)) != nil else { return ([], ["room/"]) }
        var copied: [String] = [], failed: [String] = []
        for file in ["room.png", "desk.png", "matte.png", "room.json"] {
            let from = saved.folder.appendingPathComponent(file)
            guard fm.fileExists(atPath: from.path) else { continue }
            if (try? fm.copyItem(at: from, to: to.appendingPathComponent(file))) == nil { failed.append("room/\(file)") } else { copied.append(file) }
        }
        if copied.isEmpty { try? fm.removeItem(at: to) }
        return (copied, failed)
    }

    // MARK: Color

    /// Never over a file that is there: the folder is new.
    func writeColor(in work: URL, _ encoder: JSONEncoder) throws {
        var cubes: [String: String] = [:]
        for (n, g) in [(1, edit.grade), (2, edit.grade2)] {
            guard let g, !g.isNone else { continue }
            let name = "color-camera-\(n).cube"
            guard !FileManager.default.fileExists(atPath: work.appendingPathComponent(name).path) else { continue }
            try Data(GradeTools.cubeText(g).utf8).write(to: work.appendingPathComponent(name))
            cubes["camera\(n)"] = name
        }
        let parts = (edit.gradeParts ?? [:]).mapValues { $0.filter { !$0.grade.isNone }.map { ColorList.Item(start: $0.range.start, end: $0.range.end, grade: $0.grade) } }.filter { !$0.value.isEmpty }
        let list = ColorList(take: name, camera1: edit.grade.flatMap { $0.isNone ? nil : $0 }, camera2: edit.grade2.flatMap { $0.isNone ? nil : $0 }, parts: parts.isEmpty ? nil : parts, cubes: cubes)
        let url = work.appendingPathComponent("color.json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try encoder.encode(list).write(to: url)
    }

    // MARK: Sound

    struct SoundList: Codable {
        var schema = "freethecam.sound/1"
        var take: String
        var sound: Sound
    }

    /// What was set, as measurements. The raw voice is not changed. Never over a file that is there: the folder is new.
    func writeSound(_ sound: Sound, in work: URL, _ encoder: JSONEncoder) throws {
        let url = work.appendingPathComponent("sound.json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try encoder.encode(SoundList(take: name, sound: sound)).write(to: url)
    }

    // MARK: Notes

    var noteItems: [NoteList.Item] { Self.noteItems(notes) }
    func shotList() -> String { Self.shotList(title: title, notes, general: general, kit: kit) }

    /// Where the still of the nth note is, from 1, in the folder of a finished video.
    package static func stillPath(_ number: Int) -> String { String(format: "stills/note-%02d.png", number) }

    /// `stills`: the numbers that have one.
    static func noteItems(_ notes: [(note: Note, start: Double, end: Double)], stills: Set<Int> = []) -> [NoteList.Item] {
        func r(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        return notes.enumerated().map { i, n in
            .init(number: i + 1, text: n.note.text, tag: n.note.tag?.rawValue, link: n.note.link, placement: Note.Placement.words(n.note.placement), still: stills.contains(i + 1) ? stillPath(i + 1) : nil,
                  start: r(n.start), end: r(n.end), x: r(n.note.x), y: r(n.note.y), w: r(n.note.width), h: r(n.note.height))
        }
    }

    /// The tags these notes use, in the person's order.
    static func usedTags(_ notes: [(note: Note, start: Double, end: Double)], _ kit: NoteKit) -> [NoteTag] {
        kit.used(by: notes.compactMap { $0.note.tag?.rawValue })
    }

    /// The placements these notes use, in a fixed order, with You decide last. None when no note has chosen one.
    static func usedPlacements(_ notes: [(note: Note, start: Double, end: Double)]) -> [(id: String, name: String, meaning: String)] {
        guard notes.contains(where: { $0.note.placement != nil }) else { return [] }
        let used = Set(notes.map { $0.note.placement })
        return Note.Placement.allCases.filter { used.contains($0) }.map { ($0.rawValue, $0.name, $0.meaning) }
            + (used.contains(nil) ? [("none", Note.Placement.youDecide, Note.Placement.youDecideMeaning)] : [])
    }

    static func noteList(take: String, _ notes: [(note: Note, start: Double, end: Double)], general: String = "", kit: NoteKit = .standard, stills: Set<Int> = []) -> NoteList {
        var list = NoteList(take: take, notes: noteItems(notes, stills: stills))
        list.general = general
        list.tags = usedTags(notes, kit).map { .init(id: $0.id, name: kit.name($0.id), meaning: $0.meaning) }
        list.placements = usedPlacements(notes).map { .init(id: $0.id, name: $0.name, meaning: $0.meaning) }
        return list
    }

    /// A time as minutes:seconds.
    static func clock(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t) / 60, t - Double(Int(t) / 60 * 60)) }

    /// A table cell: no bar and no line break.
    static func cell(_ s: String) -> String { s.replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "\n", with: " ") }

    /// The general notes, then what the used tags and placements mean, then one row for each note, to read down while editing.
    /// `stills`: the numbers that have a picture. nil: this list has no pictures, so no column for them.
    static func shotList(title: String, _ notes: [(note: Note, start: Double, end: Double)], general: String = "", kit: NoteKit = .standard, stills: Set<Int>? = nil) -> String {
        var out = "# Shot list: \(title)\n\n"
        if !general.isEmpty { out += "## Notes for the whole video\n\n\(general)\n\n" }
        let tags = usedTags(notes, kit), places = usedPlacements(notes)
        if !tags.isEmpty {
            out += "## What the tags mean\n\n" + tags.map { "- \(kit.name($0.id)): \($0.meaning)\n" }.joined() + "\n"
        }
        if !places.isEmpty {
            out += "## What the placements mean\n\n" + places.map { "- \($0.name): \($0.meaning)\n" }.joined() + "\n"
        }
        if !notes.isEmpty || general.isEmpty {
            if !general.isEmpty || !tags.isEmpty { out += "## Notes on the picture\n\n" }
            out += "Times are in the edited video, in minutes:seconds.\n\n| # | From | To | Tag | Placement | Link |" + (stills == nil ? "" : " Still |") + " Note |\n|---|---|---|---|---|---|" + (stills == nil ? "" : "---|") + "---|\n"
            for (i, n) in notes.enumerated() {
                let still = stills.map { $0.contains(i + 1) ? stillPath(i + 1) : "" }.map { " \($0) |" } ?? ""
                out += "| \(i + 1) | \(clock(n.start)) | \(clock(n.end)) | \(n.note.tag.map { cell(kit.name($0.rawValue)) } ?? "") | \(Note.Placement.words(n.note.placement)) | \(n.note.link.map(cell) ?? "") |\(still) \(cell(n.note.text)) |\n"
            }
        }
        return out
    }

    /// `<name>.notes.json` and `<name>.shot-list.md` beside an exported video. Nothing for no notes and no general notes, and an existing file is never replaced.
    package static func writeNotes(_ notes: [(note: Note, start: Double, end: Double)], take: String, title: String, besides video: URL, general: String = "", kit: NoteKit = .standard) throws {
        guard !notes.isEmpty || !general.isEmpty else { return }
        let fm = FileManager.default, name = video.deletingPathExtension().lastPathComponent, folder = video.deletingLastPathComponent()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let files = [("\(name).notes.json", try encoder.encode(noteList(take: take, notes, general: general, kit: kit))), ("\(name).shot-list.md", Data(shotList(title: title, notes, general: general, kit: kit).utf8))]
        if let taken = files.first(where: { fm.fileExists(atPath: folder.appendingPathComponent($0.0).path) }) { throw RecorderError("\(taken.0) is already there, so the notes were not saved.") }
        for (file, data) in files {
            let temp = folder.appendingPathComponent(".\(UUID().uuidString)")
            try data.write(to: temp)
            do { try fm.moveItem(at: temp, to: folder.appendingPathComponent(file)) } catch { try? fm.removeItem(at: temp); throw error }
        }
    }

    // MARK: Frames

    /// Whole frames a second, as editing programs count them.
    var base: Int { max(1, Int(fps.rounded())) }
    /// 29.97 and the like.
    var ntsc: Bool { abs(fps - Double(base) * 1000 / 1001) < abs(fps - Double(base)) }
    private var rate: Double { ntsc ? Double(base) * 1000 / 1001 : Double(base) }
    private func frames(_ seconds: Double) -> Int { Int((seconds * rate).rounded()) }

    private struct Clip {
        let part: Part
        /// Frames: in the edited video, and in the file.
        let at: Int, length: Int, from: Int
        /// In the file.
        let heard: [(from: Int, length: Int)]
        /// Added to get times in the video and sound files.
        let video: Int, audio: Int, second: Int
        let guests: [(part: GuestPart, heard: [(from: Int, length: Int)], audio: Int, video: Int)]
    }

    private var clips: [Clip] {
        parts.compactMap { p in
            let at = frames(p.at), length = frames(p.at + p.end - p.start) - at, from = frames(p.start)
            guard length > 0 else { return nil }
            func inFrames(_ heard: [Timeline.Range]) -> [(from: Int, length: Int)] {
                heard.compactMap { r in
                    let a = max(from, frames(r.start)), b = min(from + length, r.end >= p.end - 0.001 ? from + length : frames(r.end))
                    return b > a ? (a, b - a) : nil
                }
            }
            let heard = inFrames(p.heard), guests = (p.guests ?? []).map { g in
                (part: g, heard: inFrames(g.heard), audio: frames(p.start + (g.audioShift ?? 0)) - from, video: frames(p.start + (g.videoShift ?? 0)) - from)
            }
            return Clip(part: p, at: at, length: length, from: from, heard: heard, video: frames(p.start + (p.videoShift ?? 0)) - from, audio: frames(p.start + (p.audioShift ?? 0)) - from, second: frames(p.start + (p.camera2Shift ?? 0)) - from, guests: guests)
        }
    }

    /// Every guest there is, in order, so each keeps a track.
    private var people: [String] { (edit.guests ?? []).map(\.id) }

    private var total: Int { clips.last.map { $0.at + $0.length } ?? 0 }

    /// How much bigger than its file a camera's picture is drawn so it fills the frame, as the app draws it, and how much bigger than fitted whole inside it. nil: its shape and size are the frame's.
    private func filling(_ video: String) -> (own: Double, fitted: Double)? {
        guard let f = videos.first(where: { $0.file == video }), f.width > 0, f.height > 0, size.width > 0, size.height > 0 else { return nil }
        let x = size.width / Double(f.width), y = size.height / Double(f.height), fill = max(x, y)
        // A frame is rounded to even pixels, so nearly the same is the same.
        guard abs(fill - 1) > 0.002 || fill / min(x, y) > 1.002 else { return nil }
        return (Double(fill), Double(fill / min(x, y)))
    }

    /// How many of `length` frames from `from` a screen's file has. nil: none.
    private func within(_ file: String, _ from: Int, _ length: Int) -> Int? {
        guard let f = screens.first(where: { $0.file == file }) else { return nil }
        let n = min(length, max(1, frames(f.length)) - from)
        return n > 0 ? n : nil
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Final Cut Pro and DaVinci Resolve

    func fcpxml() -> String {
        let one = ntsc ? 1001 : 100, per = ntsc ? base * 1000 : base * 100
        func t(_ f: Int) -> String { f == 0 ? "0s" : "\(f * one)/\(per)s" }
        func path(_ folder: String, _ f: String) -> String {
            "./\(folder)/" + Self.xml(f.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? f)
        }
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE fcpxml>\n<fcpxml version=\"1.9\">\n  <resources>\n"
        out += "    <format id=\"frame\" frameDuration=\"\(one)/\(per)s\" width=\"\(Int(size.width))\" height=\"\(Int(size.height))\"/>\n"
        var ids: [String: String] = [:]
        for (folder, list, kind) in [("Video", videos, "v"), ("Screen", screens, "s"), ("Audio", audios, "a")] {
            for (i, f) in list.enumerated() {
                let id = "\(kind)\(i + 1)"
                ids["\(folder)/\(f.file)"] = id
                var about = "id=\"\(id)\" name=\"\(Self.xml(f.file))\" start=\"0s\" duration=\"\(t(max(1, frames(f.length))))\""
                if kind != "a" {
                    out += "    <format id=\"f\(id)\" frameDuration=\"\(one)/\(per)s\" width=\"\(f.width)\" height=\"\(f.height)\"/>\n"
                    about += " hasVideo=\"1\" format=\"f\(id)\""
                }
                if kind == "a" || f.hasSound { about += " hasAudio=\"1\" audioSources=\"1\" audioChannels=\"1\" audioRate=\"48000\"" }
                out += "    <asset \(about)>\n      <media-rep kind=\"original-media\" src=\"\(path(folder, f.file))\"/>\n    </asset>\n"
            }
        }
        // A note is a marker in the clip it starts in. `local` is that clip's time at its first frame.
        func marks(in c: Clip, local: Int) -> String {
            let last = c.at + c.length == total
            return notes.compactMap { n -> String? in
                let at = frames(n.start)
                guard at >= c.at, at < c.at + c.length || (last && at >= c.at) else { return nil }
                let length = min(max(1, frames(n.end) - at), max(1, c.at + c.length - at))
                let name = Self.xml((n.note.tag.map { "\(kit.name($0.rawValue)): " } ?? "") + n.note.text)
                return "              <marker start=\"\(t(local + at - c.at))\" duration=\"\(t(length))\" value=\"\(name)\"/>\n"
            }.joined()
        }
        out += "  </resources>\n  <library>\n    <event name=\"\(Self.xml(title))\">\n      <project name=\"\(Self.xml(title))\">\n"
        out += "        <sequence format=\"frame\" duration=\"\(t(total))\" tcStart=\"0s\" tcFormat=\"NDF\" audioLayout=\"stereo\" audioRate=\"48k\">\n          <spine>\n"
        for c in clips {
            guard let id = ids["Video/\(c.part.video)"] else {
                let inside = marks(in: c, local: 0)
                out += "            <gap name=\"Missing\" offset=\"\(t(c.at))\" start=\"0s\" duration=\"\(t(c.length))\"" + (inside.isEmpty ? "/>\n" : ">\n\(inside)            </gap>\n")
                continue
            }
            let own = c.part.audio == nil ? "" : " srcEnable=\"video\""
            out += "            <asset-clip ref=\"\(id)\" name=\"\(Self.xml(c.part.video))\" offset=\"\(t(c.at))\" start=\"\(t(c.from + c.video))\" duration=\"\(t(c.length))\" tcFormat=\"NDF\"\(own)>\n"
            // Programs fit a clip whole inside the frame, with bars. The app fills the frame.
            if let k = filling(c.part.video)?.fitted, k > 1.002 {
                let scale = String(format: "%.4f", k)
                out += "              <adjust-conform type=\"fit\"/>\n              <adjust-transform scale=\"\(scale) \(scale)\"/>\n"
            }
            func over(_ key: String, _ name: String, _ lane: Int, _ from: Int, _ length: Int, _ shift: Int = 0, _ role: String = "") {
                guard let id = ids[key] else { return }
                out += "              <asset-clip ref=\"\(id)\" lane=\"\(lane)\" name=\"\(Self.xml(name))\" offset=\"\(t(from + c.video))\" start=\"\(t(from + shift))\" duration=\"\(t(length))\"\(role)/>\n"
            }
            if let two = c.part.camera2 { over("Video/\(two)", two, 2, c.from, c.length, c.second) }
            if let s = c.part.screen { over("Screen/\(s)", s, 1, c.from, c.length) }
            // Above the people's lanes. One whose file ends early is only as long as its file.
            for (i, m) in (c.part.monitors ?? []).enumerated() {
                if let m, let length = within(m, c.from, c.length) { over("Screen/\(m)", m, 3 + people.count + i, c.from, length) }
            }
            if let a = c.part.audio { for h in c.heard { over("Audio/\(a)", a, -1, h.from, h.length, c.audio) } }
            // Each person in a lane and a role of their own, so they can be mixed apart.
            for g in c.guests {
                let n = people.firstIndex(of: g.part.id) ?? 0
                if let v = g.part.video { over("Video/\(v)", v, 3 + n, c.from, c.length, g.video, " srcEnable=\"video\"") }
                if let a = g.part.audio { for h in g.heard { over("Audio/\(a)", a, -2 - n, h.from, h.length, g.audio, " audioRole=\"dialogue.\(Self.xml(g.part.name.replacingOccurrences(of: ".", with: " ")))\"") } }
            }
            out += marks(in: c, local: c.from + c.video) + "            </asset-clip>\n"
        }
        return out + "          </spine>\n        </sequence>\n      </project>\n    </event>\n  </library>\n</fcpxml>\n"
    }

    // MARK: Premiere Pro

    func premiere(in folder: URL) -> String {
        let rate = "<rate><timebase>\(base)</timebase><ntsc>\(ntsc ? "TRUE" : "FALSE")</ntsc></rate>"
        var seen: Set<String> = [], count = 0
        func file(_ place: String, _ f: Source, picture: Bool) -> String {
            let id = Self.xml("\(place)-\(f.file)")
            guard seen.insert(id).inserted else { return "<file id=\"\(id)\"/>" }
            let url = folder.appendingPathComponent(place).appendingPathComponent(f.file).absoluteString
            let media = picture ? "<video><samplecharacteristics><width>\(f.width)</width><height>\(f.height)</height></samplecharacteristics></video>"
                : "<audio><samplecharacteristics><samplerate>48000</samplerate></samplecharacteristics><channelcount>1</channelcount></audio>"
            return "<file id=\"\(id)\"><name>\(Self.xml(f.file))</name><pathurl>\(Self.xml(url))</pathurl>\(rate)<duration>\(frames(f.length))</duration><media>\(media)</media></file>"
        }
        func item(_ place: String, _ list: [Source], _ name: String?, at: Int, from: Int, length: Int, picture: Bool) -> String {
            guard let name, let f = list.first(where: { $0.file == name }) else { return "" }
            count += 1
            // Premiere puts a clip in at its own size, so it is told how big to draw the camera. A screen stays at full size.
            let scale = place == "Video" ? filling(name).map { k in
                "<filter><effect><name>Basic Motion</name><effectid>basic</effectid><effectcategory>motion</effectcategory><effecttype>motion</effecttype><mediatype>video</mediatype>"
                    + "<parameter><parameterid>scale</parameterid><name>Scale</name><valuemin>0</valuemin><valuemax>1000</valuemax><value>\(String(format: "%.4f", k.own * 100))</value></parameter></effect></filter>"
            } ?? "" : ""
            let track = picture ? "" : "<sourcetrack><mediatype>audio</mediatype><trackindex>1</trackindex></sourcetrack>"
            return "          <clipitem id=\"c\(count)\"><name>\(Self.xml(name))</name><duration>\(frames(f.length))</duration>\(rate)"
                + "<start>\(at)</start><end>\(at + length)</end><in>\(from)</in><out>\(from + length)</out>\(file(place, f, picture: picture))\(scale)\(track)</clipitem>\n"
        }
        var camera = "", screen = "", second = "", voice = ""
        var monitors = [String](repeating: "", count: clips.map { $0.part.monitors?.count ?? 0 }.max() ?? 0)
        var seenGuests = [String](repeating: "", count: people.count), heardGuests = seenGuests
        for c in clips {
            camera += item("Video", videos, c.part.video, at: c.at, from: c.from + c.video, length: c.length, picture: true)
            screen += item("Screen", screens, c.part.screen, at: c.at, from: c.from, length: c.length, picture: true)
            second += item("Video", videos, c.part.camera2, at: c.at, from: c.from + c.second, length: c.length, picture: true)
            for (i, m) in (c.part.monitors ?? []).enumerated() {
                if let m, let length = within(m, c.from, c.length) { monitors[i] += item("Screen", screens, m, at: c.at, from: c.from, length: length, picture: true) }
            }
            for h in c.heard { voice += item("Audio", audios, c.part.audio, at: c.at + h.from - c.from, from: h.from + c.audio, length: h.length, picture: false) }
            for g in c.guests {
                guard let n = people.firstIndex(of: g.part.id) else { continue }
                seenGuests[n] += item("Video", videos, g.part.video, at: c.at, from: c.from + g.video, length: c.length, picture: true)
                for h in g.heard { heardGuests[n] += item("Audio", audios, g.part.audio, at: c.at + h.from - c.from, from: h.from + g.audio, length: h.length, picture: false) }
            }
        }
        func tracks(_ all: [String]) -> String { all.filter { !$0.isEmpty }.map { "\n        <track>\n\($0)        </track>" }.joined() }
        let frame = "<format><samplecharacteristics>\(rate)<width>\(Int(size.width))</width><height>\(Int(size.height))</height></samplecharacteristics></format>"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE xmeml>
        <xmeml version="4">
          <sequence id="s1">
            <name>\(Self.xml(title))</name><duration>\(total)</duration>\(rate)
            <media>
              <video>\(frame)
                <track>
        \(camera)        </track>
                <track>
        \(screen)        </track>\(tracks(monitors))\(second.isEmpty ? "" : "\n        <track>\n\(second)        </track>")\(tracks(seenGuests))
              </video>
              <audio>
                <track>
        \(voice)        </track>\(tracks(heardGuests))
              </audio>
            </media>
          </sequence>
        </xmeml>

        """
    }

    // MARK: Everything else

    func edl() -> String {
        func code(_ f: Int) -> String { String(format: "%02d:%02d:%02d:%02d", f / base / 3600, f / base / 60 % 60, f / base % 60, f % base) }
        let hour = base * 3600
        var out = "TITLE: \(title)\nFCM: NON-DROP FRAME\n\n", n = 0
        func event(_ kind: String, _ file: String, at: Int, from: Int, length: Int) {
            n += 1
            out += String(format: "%03d", n) + "  AX       \(kind.padding(toLength: 6, withPad: " ", startingAt: 0))C        "
                + [from, from + length, hour + at, hour + at + length].map(code).joined(separator: " ") + "\n* FROM CLIP NAME: \(file)\n\n"
        }
        for c in clips where videos.contains(where: { $0.file == c.part.video }) {
            event("V", c.part.video, at: c.at, from: c.from + c.video, length: c.length)
            if let a = c.part.audio { for h in c.heard { event("A", a, at: c.at + h.from - c.from, from: h.from + c.audio, length: h.length) } }
            for g in c.guests { if let a = g.part.audio { for h in g.heard { event("A", a, at: c.at + h.from - c.from, from: h.from + g.audio, length: h.length) } } }
        }
        return out
    }

    func readme(roomCopied: [String] = [], roomFailed: [String] = []) -> String {
        var lines = ["\(title)", "", "This is not the finished video. It is everything recorded for it, uncut, for editing in another program. The cuts are in separate files.",
                     "For the finished video, click Export in OpenCam and choose Video for posting.", ""]
        if videos.contains(where: { filling($0.file) != nil }) {
            lines += ["The video's frame is \(Int(size.width))x\(Int(size.height)). The camera files are whole, as the camera recorded them, so on their own they have another shape or size. edit.fcpxml and edit-premiere.xml fill the frame with them. With edit.edl, do that yourself.", ""]
        }
        func list(_ name: String, _ files: [Source], _ what: String) {
            if !files.isEmpty { lines.append("\(name)/  \(what)"); lines += files.map { "    \($0.file)" } }
        }
        list("Video", videos, "the camera")
        list("Screen", screens, "the screen")
        if !pointers.isEmpty {
            lines.append("Pointer/  where the pointer was on the screen and what was clicked, in each recording's own seconds")
            lines += pointers.map { "    \($0.lastPathComponent)" }
        }
        if !chats.isEmpty {
            lines.append("Chat/  what was written in the call's chat while recording, without private messages, in each recording's own seconds")
            lines += chats.map { "    \($0.file.lastPathComponent)" }
        }
        list("Audio", audios, people.isEmpty ? "the mic, 48 kHz" : "the mic and each guest's voice, 48 kHz, one file each")
        lines += [
            "", "To open it with the cuts already made, import one of these:", "",
            "  Final Cut Pro or DaVinci Resolve   edit.fcpxml",
            "  Premiere Pro                       edit-premiere.xml",
            "  Anything else                      edit.edl", "",
            "If it asks where the files are, point it at this folder.", "",
            "cuts.json has the same cuts for other software. Times are in seconds.",
        ]
        if transcript != nil { lines.append("transcript.txt is what was said. Words in [brackets] were cut." + (spoken.isEmpty ? "" : " transcript.json has each word with its speaker.")) }
        if parts.contains(where: { $0.monitors != nil }) {
            lines.append("Each monitor was recorded whole. Each is on a track of its own, at full size. How they shared the picture is in cuts.json.")
        } else if !screens.isEmpty { lines.append("The screen is on its own track, above the camera, at full size.") }
        if parts.contains(where: { $0.camera2 != nil }) { lines.append("Where camera 2 shows beside the first camera, it's on a track of its own, above both. Arrange them as you like: the layout is in cuts.json.") }
        if let names = edit.guests?.map(\.name), !names.isEmpty { lines.append("\(names.joined(separator: " and ")): each voice is on a track of its own, lined up with yours.") }
        if !notes.isEmpty { lines.append("notes.json and shot-list.md are what was written on the picture while editing, with times in the edited video. The notes are also markers in edit.fcpxml.") }
        if !general.isEmpty { lines.append(notes.isEmpty ? "notes.json and shot-list.md hold notes about editing the whole video. Read them first." : "They also begin with notes about editing the whole video. Read them first.") }
        if edit.hasColor {
            let cubes = [edit.grade, edit.grade2].enumerated().compactMap { i, g in g.map { !$0.isNone } == true ? "color-camera-\(i + 1).cube" : nil }
            lines.append("The raw files have no color change. color.json says what was set" + (cubes.isEmpty ? "." : ", and \(cubes.joined(separator: " and ")) \(cubes.count == 1 ? "is" : "are") the same color, to put on that camera's clips."))
        }
        if edit.clean, edit.sound != nil { lines.append("The raw voice has no sound change. sound.json says what was set.") }
        if !roomCopied.isEmpty {
            let what = [("room.png", "room.png is the picture"), ("desk.png", "desk.png is the room's desk below the desk line, if you want it in front"), ("matte.png", "matte.png is where the camera shows over the room (white) and where the room does (black)"), ("room.json", "room.json says how it was made")].filter { roomCopied.contains($0.0) }.map(\.1)
            lines.append("room/ has the frame expansion the take sits in: " + what.joined(separator: ", ") + ". The raw files are the camera alone, without the expansion.")
        }
        if !edit.hidden.isEmpty { lines.append("Blurs are not in here. These are the raw recordings, so anything that was blurred can be seen.") }
        if coveredKeys { lines.append("Covered keys are not covered in here. These are the raw recordings, so the keys and passwords in the screen recording can be read.") }
        let lost = missing + roomFailed
        if !lost.isEmpty { lines += ["", "Could not be found, and is not in here:"] + lost.map { "    \($0)" } }
        return lines.joined(separator: "\n") + "\n"
    }

    static func spoken(_ words: [Word], _ t: Timeline, _ pieces: [Timeline.Piece], host: String) -> [FinishedPackage.WordList.Item] {
        func r(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        let isCut = t.wordCuts(), names = t.speakers(host: host)
        return words.map { w in
            let start = t.output(of: w, pieces)
            return .init(text: w.text, start: r(start), end: r(start + max(0, w.end - w.start)), speaker: w.who.map { names[$0] ?? Guest.unnamed } ?? host, cut: isCut(w) ? true : nil)
        }
    }

    static func transcript(_ words: [Word], _ t: Timeline, _ pieces: [Timeline.Piece], host: String = Speaker.you) -> String {
        let wordCut = t.wordCuts(), names = t.speakers(host: host)
        var out = "", cut = false, last: Word?
        for w in words {
            let isCut = wordCut(w)
            if let l = last {
                if cut, !isCut { out += "]" }
                out += l.cut != w.cut || l.who != w.who || w.start - l.end > 0.8 ? "\n\n" : " "
            }
            if last == nil || out.hasSuffix("\n\n") {
                let s = Int(t.output(of: w, pieces))
                if cut, isCut { out.insert("]", at: out.index(out.endIndex, offsetBy: -2)); cut = false }
                out += String(format: "%02d:%02d  ", s / 60, s % 60)
                if t.guests?.isEmpty == false { out += (w.who.map { names[$0] ?? Guest.unnamed } ?? host) + ": " }
            }
            if isCut, !cut { out += "[" }
            out += w.text
            cut = isCut
            last = w
        }
        return out + (cut ? "]" : "") + "\n"
    }
}
