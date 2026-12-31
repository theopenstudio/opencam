import Foundation

/// Someone else in the take. Their voice is a track of its own, beside the take's mic. Their picture is the shared screen's card (a call), or a file of their own.
/// Kept in the take's timeline, so changing one can be undone. New in 1.100.
package struct Guest: Codable, Equatable, Identifiable {
    /// Also in the layouts: the card `guest:<id>`, for a guest with a picture of their own.
    package var id: String
    package var name: String
    /// Reserved for host-recorded display video. Never an identity admitted at the door.
    package static let screenPrefix = "guest-screen-"
    /// The files with their voice, for each recording. Their time is the recording's time plus `offset`.
    package var voices: [String: [Timeline.Picture]]
    /// The files with their picture, the same way. nil: they are on the shared screen.
    package var pictures: [String: [Timeline.Picture]]?
    /// nil: 1.
    package var volume: Double?
    /// Their whole voice is off.
    package var muted: Bool?
    /// Where only their voice is silent, in the take's time.
    package var quiet: [Timeline.Range]?
    /// Remove noise, and how the voice sounds. The sound needs Remove noise, as for yours.
    package var clean: Bool?
    package var sound: Sound?
    /// Which of the chat's colors they had in the call. nil: by their place among the guests. New in 1.140.
    package var color: Int?

    package static let unnamed = "Guest"
    package static let loudest = 2.0

    package init(id: String = UUID().uuidString, name: String = unnamed, voices: [String: [Timeline.Picture]] = [:], pictures: [String: [Timeline.Picture]]? = nil) {
        self.id = id
        self.name = name
        self.voices = voices
        self.pictures = pictures
    }

    /// How loud they play, never outside what can be picked.
    package var gain: Double { volume.map { $0.isFinite ? min(max($0, 0), Self.loudest) : 1 } ?? 1 }
    package var files: [String] { (Array(voices.values) + Array((pictures ?? [:]).values)).flatMap { $0 }.map(\.file) }
    package var card: CardSource? { pictures?.values.contains { !$0.isEmpty } == true ? .guest(id) : nil }

    /// Beside the take's movie, for the voice of a call: `<take>.guest-1.WAV`.
    package static func voiceURL(for movie: URL, _ n: Int = 1) -> URL { movie.deletingPathExtension().appendingPathExtension("guest-\(n).WAV") }

    /// The ones there are, in order.
    package static func voiceURLs(for movie: URL) -> [URL] {
        var out: [URL] = []
        while true {
            let next = voiceURL(for: movie, out.count + 1)
            guard FileManager.default.fileExists(atPath: next.path) else { return out }
            out.append(next)
        }
    }
}

extension Timeline {
    package var guestFiles: [String] { (guests ?? []).flatMap(\.files) }

    package func guest(_ id: String) -> Guest? { guests?.first { $0.id == id } }

    package mutating func changeGuest(_ id: String, _ body: (inout Guest) -> Void) {
        guard let i = guests?.firstIndex(where: { $0.id == id }) else { return }
        body(&guests![i])
    }

    /// The guest on the shared screen gets what a call recorded for `movie`. A take that has one keeps it, with the new recording added.
    package mutating func addCall(_ voice: String, for movie: String, length: Double) {
        let one = Picture(file: voice, offset: 0, length: length)
        var all = guests ?? []
        if let i = all.firstIndex(where: { $0.pictures == nil }) { all[i].voices[movie] = [one] } else { all.append(Guest(voices: [movie: [one]])) }
        guests = all
    }
}

extension Guest {
    /// On a take that has just been recorded: the sound of the call, if any was. true: there is a guest now.
    @discardableResult package static func attach(to movie: URL, length: Double, marks: [Mark], splits: [Double] = [], removed: [Mark] = []) throws -> Bool {
        guard let voice = voiceURLs(for: movie).first else { return false }
        var edit = try Edit.load(for: movie)
        var t = edit.timeline ?? Timeline(marks: marks, splits: splits, removed: removed)
        t.addCall(voice.lastPathComponent, for: movie.lastPathComponent, length: length)
        edit.timeline = t
        try edit.save(for: movie)
        return true
    }
}

/// What each person is called where who said what is written.
package enum Speaker {
    /// You, with no name set.
    package static let you = "You"

    /// Your name as Settings, Calls shows it, which is what guests see.
    package static func host(_ settings: UserDefaults = .standard) -> String {
        let typed = clean(settings.string(forKey: "call.name") ?? "")
        let name = typed.isEmpty ? NSFullUserName().split(separator: " ").first.map(String.init) ?? "" : typed
        return name.isEmpty ? you : name
    }

    /// Other people type their names: one line.
    package static func clean(_ name: String) -> String {
        name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

extension Timeline {
    /// Each guest's name by id: the last one given to them. Two with the same name, or one with yours, are told apart: Sam, Sam 2.
    package func speakers(host: String) -> [String: String] {
        var out: [String: String] = [:]
        for g in guests ?? [] {
            let typed = Speaker.clean(g.name)
            // "Your guest" is what the call says of somebody who gave no name.
            let base = typed.isEmpty || typed == "Your guest" ? Guest.unnamed : typed
            var name = base, n = 2
            while name == host || out.values.contains(name) { (name, n) = ("\(base) \(n)", n + 1) }
            out[g.id] = name
        }
        return out
    }
}

/// Who talks when. Worked out from the voices when a take ends, for editing later. New in 1.100.
package struct Turn: Codable, Equatable {
    /// `me`, or a guest's id.
    package var who: String
    package var start: Double, end: Double
    package static let me = "me"

    package init(who: String, start: Double, end: Double) {
        self.who = who
        self.start = start
        self.end = end
    }
}

extension Timeline {
    /// A guest who came in by link: their own recording, a file for each stretch of `movie` it covers. Files already there stay,
    /// so pieces that arrive late add to what came first. Where no layout of the recording has their card, they go beside you,
    /// as a guest added from a file does; where one has it, the layout picked while recording is kept.
    package mutating func addLinkGuest(_ id: String, name: String, in movie: String, _ shots: [Picture], layouts: SceneFile, has: [CardSource], color: Int? = nil) {
        var all = guests ?? []
        let i = all.firstIndex { $0.id == id } ?? {
            all.append(Guest(id: id, name: name.isEmpty ? Guest.unnamed : name))
            return all.count - 1
        }()
        if all[i].name == Guest.unnamed, !name.isEmpty { all[i].name = name }
        if all[i].color == nil { all[i].color = color }
        let new = shots.filter { s in !(all[i].pictures?[movie] ?? []).contains { $0.file == s.file } }
        guests = all
        guard !new.isEmpty else { return }
        all[i].pictures = (all[i].pictures ?? [:]).merging([movie: (all[i].pictures?[movie] ?? []) + new]) { $1 }
        if !id.hasPrefix(Guest.screenPrefix) { all[i].voices[movie] = (all[i].voices[movie] ?? []) + new }
        guests = all

        // A share is available in the editor without changing the recorded composition.
        guard !id.hasPrefix(Guest.screenPrefix) else { return }
        let card = CardSource.guest(id)
        var changes = scenes?[movie] ?? layouts.changes
        if changes.isEmpty { changes = [.init(at: 0, scene: SceneLayout())] }
        guard !changes.contains(where: { $0.scene.cards?.contains { $0.source == card } == true }) else { return }
        let shape = frame ?? layouts.frame, has = has.contains(card) ? has : has + [card]
        for k in changes.indices {
            let scene = changes[k].scene
            changes[k].scene = scene.isJustMe ? scene.arranged(shape == .tall ? .stack : .side, has: has, main: card, shape) : scene.showing(card, has: has, shape)
        }
        scenes = (scenes ?? [:]).merging([movie: changes]) { $1 }
    }

    /// The cards a recording has to lay out, as far as its files and this timeline say.
    package func cards(for movie: URL) -> [CardSource] {
        let file = movie.lastPathComponent
        return [.me] + (guests ?? []).filter { $0.pictures?[file]?.isEmpty == false }.map { .guest($0.id) }
            + (angles?[file]?.isEmpty == false ? [.camera2] : []) + (SceneFile.screenURLs(for: movie).isEmpty ? [] : [.screen(0)])
            + SceneFile.monitorURLs(for: movie).enumerated().compactMap { $0.element.isEmpty ? nil : .screen($0.offset + 1) }
    }
}

extension Guest {
    /// On a take that isn't open in the editor: a guest's recording from a call link, as `Timeline.addLinkGuest` puts it.
    package static func attachLink(to movie: URL, id: String, name: String, _ shots: [Timeline.Picture], color: Int? = nil) throws {
        var edit = try Edit.load(for: movie)
        let take = Take.load(for: movie)
        var t = edit.timeline ?? Timeline(marks: take?.marks ?? [], splits: take?.splits ?? [], removed: take?.removed ?? [])
        t.addLinkGuest(id, name: name, in: movie.lastPathComponent, shots, layouts: SceneFile.load(for: movie) ?? SceneFile(), has: t.cards(for: movie), color: color)
        edit.timeline = t
        try edit.save(for: movie)
    }
}
