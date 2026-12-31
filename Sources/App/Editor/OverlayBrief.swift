import Document
import Editing
import Foundation
import Interop
import Jobs

/// Everything Claude is told when it makes overlays. The page before a job shows it, and the job is sent the same one, so they can't differ.
struct OverlayBrief: Equatable, Identifiable {
    struct Item: Equatable, Identifiable {
        /// Why Claude doesn't get it.
        enum Skip: String { case empty = "Nothing written on it", cut = "In a part you cut" }

        let id: UUID
        let tag: Note.Tag?
        let tagName: String?
        /// What the tag asks for, in the person's words.
        let meaning: String
        let text: String
        let link: String?
        let placement: Note.Placement?
        /// In the recording, which is what layers are saved in, so later cuts don't move them.
        let start: Double, end: Double
        /// Where the note is on the picture, in words.
        let place: String
        let skip: Skip?
        /// A transition, which the app draws itself. Claude isn't asked.
        let look: FilmTransition?

        var times: String { String(format: "%.1f to %.1f seconds", start, end) }
        /// Without the numbers.
        var shortPlace: String { place.components(separatedBy: " (").first ?? place }

        fileprivate var line: String {
            var out = "- \(times): \(text.isEmpty ? "(no words, go by the tag or link)" : text)"
            if let tagName { out += "\n  Tag: \(tagName)\(meaning.isEmpty ? "" : ". \(meaning)")" }
            if let link { out += "\n  Link: \(link)" }
            if let placement { out += "\n  Show it: \(placement.name). \(placement.meaning)" }
            return out + "\n  Where the note is: \(place)\n  Note id: \(id.uuidString)"
        }
    }

    let id = UUID()
    let take: URL
    let suggestionSession: UUID?
    /// Every note, in order, also the ones that are skipped.
    let items: [Item]
    /// For the whole video. Empty if the person wrote none.
    let whole: String

    init(_ timeline: Timeline, take: URL, kit: NoteKit = .standard, length: Double, files: Set<String> = [],
         suggestions: (session: UUID, notes: [Note])? = nil) {
        suggestionSession = suggestions?.session
        var t = timeline
        if let suggestions { t.notes = suggestions.notes }
        self.take = take
        // As exports say it: an untouched template is nobody's words.
        whole = suggestions == nil ? kit.exportedGeneral(t) : ""
        let kept = Set(t.placedNotes(in: length, files: files).map(\.note.id))
        items = (t.notes ?? []).sorted { $0.start < $1.start }.map { n in
            let text = n.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let start = max(0, n.start), until = n.isTransition ? n.transitionLayer(in: length)?.end ?? length : n.end ?? length
            return Item(id: n.id, tag: n.tag, tagName: n.tag.map { kit.name($0.rawValue) }, meaning: n.tag.map { kit.meaning($0.rawValue) } ?? "",
                        text: text, link: n.link, placement: n.placement, start: start, end: max(min(until, length), start), place: suggestions == nil ? FinishedPackage.place(n) : "Use the placement in the text or choose a clear spot",
                        skip: text.isEmpty && n.tag == nil && n.link == nil ? .empty : kept.contains(n.id) ? nil : .cut, look: n.isTransition ? n.look : nil)
        }
    }

    var sent: [Item] { items.filter { $0.skip == nil && $0.look == nil } }
    /// The transitions, which the app makes itself.
    var own: [Item] { items.filter { $0.skip == nil && $0.look != nil } }
    var isEmpty: Bool { sent.isEmpty && own.isEmpty && whole.isEmpty }
    /// Nothing for Claude.
    var isOwnOnly: Bool { sent.isEmpty && whole.isEmpty && !own.isEmpty }
    /// What the app holds the job to.
    var overlays: Job.Overlays { .init(notes: sent.map { .init(id: $0.id.uuidString, text: $0.text.isEmpty ? $0.tagName ?? $0.link ?? "A note without words" : $0.text) }, whole: !whole.isEmpty) }

    /// What the job is asked.
    var sentence: String {
        var out = "\(Job.overlaysStart)\(sent.isEmpty ? "" : ", as my notes ask")."
        if suggestionSession != nil { out = Job.approvedOverlaysStart + ". These note IDs exist only in this brief. Do not look up other notes." }
        out += "\n\nMake only what is asked for below, and nothing else. Lay each caption, zoom, picture, graphic, clip and sound on the take with set_layers, so I can move and change each one. Don't make a finished video. My cuts and timing stay as they are."
        out += " If there are files with my instructions and lessons, read them first: they say how things should look and sound, not what else to add. Where they say to make a video or to save somewhere else, lay it on the take instead."
        if !sent.isEmpty {
            out += "\n\nMy notes, with when each one shows in the recording:\n" + sent.map(\.line).joined(separator: "\n")
            out += "\n\nOn every layer, put the id of the note it is for, as note."
            if suggestionSession == nil { out += " OpenCam then takes that note off the picture." }
            out += " If you can't do all a note asks, lay nothing for it and tell me what is missing under could_not."
            out += "\n\nDo what each note says, and not something like it. A note about how the footage looks, such as a reveal, a shake or a color, is an effect on the whole picture, never a title or a card. Use no words, people or quotes I didn't ask for."
            if sent.count + own.count < items.count { out += "\nget_notes may list more. Leave those: they are empty, or in a part I cut." }
        }
        if !own.isEmpty { out += "\n\nOpenCam already put my transition\(own.count == 1 ? "" : "s") on the film. Leave \(own.count == 1 ? "it" : "them") alone." }
        if !whole.isEmpty { out += "\n\nFor the whole video:\n\(whole)" }
        return out
    }
}
