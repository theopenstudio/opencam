import Document
import Editing
import Foundation
import Render

/// The one readable text of a take: what was said, by whom, and the room's chat written while it recorded.
/// Copy Transcript, Save Transcript and an AI program that asks all get it from here. It is the whole recording, not the cut video.
package struct TakeTranscript {
    package struct Said: Equatable {
        /// Seconds in the take.
        package let at: Double
        /// The guest. nil: you.
        package let who: String?
        package let name: String
        package let text: String

        package init(at: Double, who: String?, name: String, text: String) {
            (self.at, self.who, self.name, self.text) = (at, who, name, text)
        }
    }

    package struct Note: Equatable {
        package let at: Double
        /// Who wrote it, by name.
        package let name: String
        /// The one guest you wrote it to, by name. nil: everyone, or it was to you.
        package let to: String?
        /// Between you and one guest.
        package let only: Bool
        package let text: String

        package init(at: Double, name: String, to: String? = nil, only: Bool = false, text: String) {
            (self.at, self.name, self.to, self.only, self.text) = (at, name, to, only, text)
        }
    }

    package var title: String
    package var date: Date?
    package var length: Double
    /// Your name.
    package var host = Speaker.you
    /// Without you.
    package var people: [String] = []
    /// Every word, in the order it was said, with `who`. Times are in the whole take.
    package var words: [Word] = []
    package var names: [String: String] = [:]
    package var chat: [Note] = []
    /// Voice files of the take.
    package var wavs: [URL] = []
    /// Those of them that haven't been listened to yet.
    package var unheard: [URL] = []
    /// Whose words aren't here, because their recording can't be found.
    package var lost: [String] = []

    package init(title: String, date: Date?, length: Double, host: String = Speaker.you) {
        (self.title, self.date, self.length, self.host) = (title, date, length, host)
    }

    /// Who a word or a line is by.
    package func name(of who: String?) -> String { who.map { names[$0] ?? Guest.unnamed } ?? host }

    /// Everything said has been written down.
    package var made: Bool { unheard.isEmpty && !wavs.isEmpty }

    // MARK: Reading a take

    /// From what is on disk. Nothing is listened to and nothing is written.
    package static func read(_ movie: URL, host: String = Speaker.you) async throws -> TakeTranscript {
        let edit = try Edit.load(for: movie), recording = Take.load(for: movie)
        let timeline = edit.timeline ?? Timeline(marks: recording?.marks ?? [], splits: recording?.splits ?? [], removed: recording?.removed ?? [])
        let script = recording?.script?.lines, more = edit.more ?? []
        // A movie that can't be opened still has its words and its chat.
        var media = try? await EditMedia.open(movie: movie, wav: EditMedia.wav(of: movie))
        /// This recording and what continues it, on one clock.
        var hosts: [(movie: URL, media: EditMedia?, length: Double)] = [(movie, media, media?.ownLength ?? recording?.duration ?? 0)]
        for part in more {
            let url = EditMedia.find(part.file, near: movie) ?? movie.deletingLastPathComponent().appendingPathComponent(part.file)
            hosts.append((url, try? await EditMedia.open(movie: url, wav: EditMedia.wav(of: url)), part.length))
        }
        var out = TakeTranscript(title: edit.title ?? movie.deletingPathExtension().lastPathComponent,
                                 date: recording?.startedAt ?? (try? movie.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
                                 length: hosts.reduce(0) { $0 + $1.length }, host: host)

        // Everyone gets a name of their own, also two who never typed one.
        let guests = timeline.guests ?? []
        out.names = timeline.speakers(host: host)
        // Beside a screen recording it's what the Mac played, not a person.
        if recording?.isOfScreen != true { out.people = guests.compactMap { out.names[$0.id] } }

        for file in Set(guests.flatMap { $0.voices.values.flatMap { $0 }.map(\.file) }) {
            guard let url = EditMedia.find(file, near: movie), let one = try? await EditMedia.open(movie: url, wav: EditMedia.wav(of: url)) else { continue }
            media?.guests[file] = one
        }

        var saved: [URL: [Word]] = [:]
        func hear(_ wav: URL) async {
            guard !out.wavs.contains(wav) else { return }
            out.wavs.append(wav)
            if let words = await AgentLibrary.said(wav, script: script) { saved[wav] = words } else { out.unheard.append(wav) }
        }

        var at = 0.0
        for one in hosts {
            if let wav = EditMedia.wav(of: one.movie) {
                await hear(wav)
                // Where one recording runs into the next, its words end with it.
                let end = more.isEmpty ? Double.infinity : one.length
                out.words += (saved[wav] ?? []).filter { $0.start < end }.map { Word(text: $0.text, start: $0.start + at, end: min($0.end, end) + at) }
            }
            if let own = one.media, let media {
                for g in guests {
                    for shot in media.guestVoice(g, of: own, in: .init(start: 0, end: one.length)) {
                        if let wav = EditMedia.wav(of: shot.media.movie) { await hear(wav) }
                    }
                    out.words += media.words(of: g, in: own, length: one.length) { saved[$0] }
                        .map { Word(text: $0.text, start: $0.start + at, end: $0.end + at, who: $0.who) }
                }
            }
            for line in ChatTrack.load(for: one.movie)?.lines ?? [] {
                let theirs = line.from.map { out.names[$0] ?? Speaker.clean(line.name) }
                if let theirs, recording?.isOfScreen != true, !out.people.contains(theirs) { out.people.append(theirs) }
                out.chat.append(Note(at: line.t + at, name: theirs ?? host, to: line.to.map { id in out.names[id] ?? "a guest" }, only: line.only, text: Speaker.clean(line.text)))
            }
            at += one.length
        }
        out.lost = guests.filter { g in g.voices.values.flatMap { $0 }.contains { media?.guests[$0.file] == nil } }.compactMap { out.names[$0.id] }
        out.words.sort { $0.start < $1.start }
        out.chat.sort { $0.at < $1.at }
        return out
    }

    // MARK: Lines and turns

    /// Each person's words split into lines by themselves, so two who talk at once aren't mixed, then in order of time.
    /// With one person this is `Tidy.lines`.
    package static func lines(_ words: [Word]) -> [(who: String?, line: Tidy.Line)] {
        var people: [String?] = []
        for w in words where !people.contains(w.who) { people.append(w.who) }
        return people.flatMap { who in Tidy.lines(words.filter { $0.who == who }).map { (who: who, line: $0) } }
            .enumerated().sorted { ($0.element.line.start, $0.offset) < ($1.element.line.start, $1.offset) }.map(\.element)
    }

    /// Lines of the same person with nothing from anybody else between them are one turn, until a pause.
    package var turns: [Said] {
        var out: [Said] = [], end = 0.0
        for (who, line) in Self.lines(words) {
            if let last = out.last, last.who == who, line.start - end < 2, last.text.count < 700 {
                out[out.count - 1] = Said(at: last.at, who: who, name: last.name, text: last.text + " " + line.text)
            } else {
                out.append(Said(at: line.start, who: who, name: name(of: who), text: line.text))
            }
            end = line.end
        }
        return out
    }

    // MARK: The text

    package static func clock(_ seconds: Double) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds)) : 0
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }

    package var text: String {
        var out = [Speaker.clean(title)]
        if let date {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "d MMMM yyyy, HH:mm"
            out.append(format.string(from: date))
        }
        out.append("Length: " + Self.clock(length))
        out.append("Who was there: " + (["\(host) (recorded it)"] + people).joined(separator: ", "))
        out += lost.map { "\($0)'s recording can't be found, so what \($0) said is missing." }
        out.append("")
        let said = turns
        out += said.isEmpty ? [made ? "No speech was found." : "Nothing has been written down yet."] : said.map { "[\(Self.clock($0.at))] \($0.name): \($0.text)" }
        if !chat.isEmpty {
            out += ["", "Chat"]
            out += chat.map { "[\(Self.clock($0.at))] \($0.name)\($0.to.map { " to \($0)" } ?? "")\($0.only ? " (only you)" : ""): \($0.text)" }
        }
        return out.joined(separator: "\n") + "\n"
    }
}
