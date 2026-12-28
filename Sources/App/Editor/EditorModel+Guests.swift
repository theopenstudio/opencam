import Document
import Editing
import Foundation
import Render

extension Guest {
    /// Theirs alone: what you pick for your voice never changes it.
    var voiceChoice: VoiceChoice { .init(clean: clean == true, sound: clean == true ? sound : nil) }
}

/// The other person in a podcast take: a voice of their own, and a card.
extension EditorModel {
    var guests: [Guest] { timeline.guests ?? [] }

    /// Each guest file with the voice it should have.
    nonisolated static func guestVoices(_ t: Timeline) -> [String: VoiceChoice] {
        (t.guests ?? []).reduce(into: [:]) { out, g in for file in g.files { out[file] = g.voiceChoice } }
    }

    /// What can't be opened is left out. A guest's voice keeps its own tone, so it's never fitted to yours.
    nonisolated static func openGuests(_ wanted: [String: VoiceChoice], near movie: URL, stop: VoiceSound.Stop? = nil) async throws -> [String: EditMedia] {
        var out: [String: EditMedia] = [:]
        for (file, choice) in wanted.sorted(by: { $0.key < $1.key }) {
            guard let url = EditMedia.find(file, near: movie) else { continue }
            let wav = EditMedia.wav(of: url)
            var voice: URL?
            if let wav { voice = try await cleaned(wav, voice: choice, main: wav, stop: stop) }
            if let media = try? await EditMedia.open(movie: url, wav: wav, voice: voice) { out[file] = media }
        }
        return out
    }

    /// Opens what the guests need now, when that changed: a guest came or went, or their voice should sound different.
    /// What plays goes on until it's there.
    func syncGuests() {
        let wanted = Self.guestVoices(timeline)
        guard !closed, media != nil, wanted != guestsAsked else { return }
        guestsAsked = wanted
        guestStop?.stop()
        guestWork?.cancel()
        guestTicket &+= 1
        let ticket = guestTicket, movie = take.movie, stop = VoiceSound.Stop(), came = Set(wanted.keys) != Set(guestsMade.keys)
        guestStop = stop
        let work = Task.detached(priority: .userInitiated) { try await Self.openGuests(wanted, near: movie, stop: stop) }
        guestWork = Task {
            do {
                let new = try await work.value
                guard ticket == guestTicket, !closed else { return }
                setGuests(new)
                guestsMade = wanted
                rebuild()
                if came {
                    await hearPeaks()
                    await loadWords()
                    hearTurns()
                }
            } catch {
                guard ticket == guestTicket, !closed else { return }
                problem = "Could not change your guest's voice: \(error.localizedDescription)"
                // Back to a voice that needs nothing made.
                change("Guest As Recorded") { t in
                    for i in (t.guests ?? []).indices { t.guests?[i].clean = nil; t.guests?[i].sound = nil }
                }
            }
        }
    }

    var guestsReady: Bool { Self.guestVoices(timeline) == guestsMade }

    /// How loud it is, with everyone in it, so nothing is taken for a pause while somebody else talks.
    nonisolated static func peaks(_ media: EditMedia, _ t: Timeline) throws -> [Float] {
        var out = try media.allPeaks(), at = 0.0
        guard t.guests?.isEmpty == false else { return out }
        for part in media.files(in: .init(start: 0, end: media.length)) {
            if let host = part.media { try addGuests(t, to: &out, media, host, at: at, part.range.length) }
            at += part.range.length
        }
        return out
    }

    nonisolated static func peaks(of part: EditMedia, _ media: EditMedia, _ t: Timeline) throws -> [Float] {
        var out = part.hasVoice ? try EditMedia.peaks(of: part.voiceURL) : []
        try addGuests(t, to: &out, media, part, at: 0, part.ownLength)
        return out
    }

    private nonisolated static func addGuests(_ t: Timeline, to out: inout [Float], _ media: EditMedia, _ host: EditMedia, at: Double, _ length: Double) throws {
        let rate = EditMedia.peakRate
        for g in t.guests ?? [] where g.muted != true {
            for shot in media.guestVoice(g, of: host, in: .init(start: 0, end: length)) {
                let theirs = try EditMedia.peaks(of: shot.media.voiceURL)
                let from = Int(((shot.range.start + shot.shift) * rate).rounded()), to = Int(((at + shot.range.start) * rate).rounded()), n = Int(shot.range.length * rate)
                if out.count < to + n { out += [Float](repeating: 0, count: to + n - out.count) }
                for i in 0..<n where from + i >= 0 && from + i < theirs.count { out[to + i] = max(out[to + i], theirs[from + i]) }
            }
        }
    }

    /// What the guests said in `host`, in its time, from what is saved beside each of their files.
    func guestWords(_ host: EditMedia, length: Double, _ saved: (URL) -> [Word]?) -> [Word] {
        guard let media else { return [] }
        return guests.filter { $0.muted != true }.flatMap { g in
            media.guestVoice(g, of: host, in: .init(start: 0, end: length)).flatMap { shot -> [Word] in
                (EditMedia.wav(of: shot.media.movie).flatMap(saved) ?? []).compactMap { w in
                    let start = w.start - shot.shift, end = w.end - shot.shift
                    guard start >= shot.range.start, start < shot.range.end else { return nil }
                    return Word(text: w.text, start: start, end: min(end, shot.range.end), who: g.id)
                }
            }
        }
    }

    /// The files to listen to for what they said.
    var guestWavs: [URL] { (media?.guests ?? [:]).sorted { $0.key < $1.key }.compactMap { EditMedia.wav(of: $0.value.movie) } }

    func name(of who: String?) -> String? { who.flatMap { id in guests.first { $0.id == id }?.name } }

    /// Who talks when, worked out again and saved with the take.
    func hearTurns() {
        let edit = Edit(timeline: timeline, more: parts), movie = take.movie
        Task { keep(turns: await Task.detached(priority: .utility) { try? await BlockingRead.run { _ in Turns.hear(edit, movie) } }.value) }
    }

    // MARK: Changing one

    func changeGuest(_ id: String, _ name: String, _ body: (inout Guest) -> Void) { change(name) { $0.changeGuest(id, body) } }

    func renameGuest(_ id: String, to raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        changeGuest(id, "Rename Guest") { $0.name = name.isEmpty ? Guest.unnamed : name }
    }

    /// Silence for them only, where the selected part is.
    func silenceGuest(_ id: String) {
        guard case let .clip(r)? = selection else { return }
        changeGuest(id, "Silence Guest") { g in
            var t = Timeline()
            t.quiet = g.quiet ?? []
            t.toggleQuiet(r, in: length)
            g.quiet = t.quiet.isEmpty ? nil : t.quiet
        }
    }

    /// The take as if they were never added. Their files stay, and undo brings them back.
    func removeGuest(_ id: String) {
        change("Remove Guest") { t in
            for m in recordings { lay(&t, m) { $0.hiding(.guest(id), has: cards(m), $1) } }
            t.guests?.removeAll { $0.id == id }
            if t.guests?.isEmpty == true { t.guests = nil }
        }
    }

    private var recordings: [EditMedia] { media.map { [$0] + $0.more.compactMap(\.media) } ?? [] }

    /// A file of their own, lined up with each recording. A guest who was on a call keeps their name and settings, and gets this picture and voice instead.
    func addGuest(with movie: URL, at places: [Place], name: String) async throws {
        let file = movie.lastPathComponent
        let added = try await Self.openGuests([file: .init(clean: false, sound: nil)], near: movie)
        guard !closed, let length = added[file]?.ownLength else { throw CocoaError(.fileReadUnknown) }
        setGuests((media?.guests ?? [:]).merging(added) { $1 })
        change("Add Guest") { t in
            var all = t.guests ?? []
            let i = all.firstIndex { $0.pictures == nil } ?? { all.append(Guest()); return all.count - 1 }()
            let first = all[i].pictures == nil
            var pictures: [String: [Timeline.Picture]] = [:]
            for p in places { pictures[p.host, default: []].append(.init(file: file, offset: p.offset, length: length, from: name, start: p.start, end: p.end)) }
            // Only where the file is: the rest of the call stays as it was.
            for (host, new) in pictures { all[i].voices[host] = (all[i].voices[host] ?? []) + new }
            all[i].pictures = pictures
            if all[i].name == Guest.unnamed { all[i].name = name }
            let card = CardSource.guest(all[i].id)
            t.guests = all
            guard first else { return }
            for m in recordings where pictures[m.movie.lastPathComponent] != nil {
                // They were seen in the call's window until now.
                let called = all[i].voices[m.movie.lastPathComponent]?.contains { $0.file != file } == true, has = cards(m, t)
                lay(&t, m) { scene, shape in
                    scene.isJustMe || called && scene.shows(.screen(0)) ? scene.arranged(shape == .tall ? .stack : .side, has: has, main: card, shape) : scene.showing(card, has: has, shape)
                }
            }
        }
    }

    /// A guest who came in by a call link: their own recording, a stretch at a time as it arrives after the take ended.
    /// One undo step each time. The same as `Guest.attachLink` does for a take that isn't open.
    func addLinkGuest(_ id: String, name: String, in movie: URL, _ shots: [Timeline.Picture]) {
        let file = movie.lastPathComponent, m = recordings.first { $0.movie.lastPathComponent == file }
        change("Add Guest") { t in
            t.addLinkGuest(id, name: name, in: file, shots, layouts: m.map { $0.layouts(t) } ?? SceneFile.load(for: movie) ?? SceneFile(),
                           has: m.map { cards($0, t) } ?? t.cards(for: movie))
        }
    }

    /// Changes every layout of one recording.
    private func lay(_ t: inout Timeline, _ m: EditMedia, _ body: (SceneLayout, FrameShape) -> SceneLayout) {
        var file = m.layouts(t)
        if file.changes.isEmpty { file.changes = [.init(at: 0, scene: SceneLayout())] }
        let before = file.changes
        for i in file.changes.indices { file.changes[i].scene = body(file.changes[i].scene, file.frame) }
        if file.changes != before { t.scenes = (t.scenes ?? [:]).merging([m.movie.lastPathComponent: file.changes]) { $1 } }
    }
}
