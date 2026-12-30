import AVFoundation
import Document
import Render

extension EditMedia {
    /// `r` divided where a shot begins or ends, with the one that plays there.
    private static func split(_ r: Timeline.Range, by shots: [Shot]) -> [(Timeline.Range, Shot?)] {
        let points = Set([r.start, r.end] + shots.flatMap { [$0.range.start, $0.range.end] }.filter { $0 > r.start && $0 < r.end }).sorted()
        return zip(points, points.dropFirst()).map { a, b in (.init(start: a, end: b), shots.first { $0.range.start <= a && $0.range.end >= b }) }
    }

    /// Every recording, and how they are cut together.
    package func raw(_ t: Timeline, name: String, title: String, fileTitle: String? = nil, words: [Word]?, kit: NoteKit = .standard, host: String = Speaker.you) -> RawPackage {
        // Parts that are switched off too.
        var all = [self] + more.compactMap(\.media), missing: [String] = []
        for file in Set(t.files).sorted() {
            if let m = fills[file] { all.append(m) } else { missing.append(t.cuts.first { $0.fill?.file == file && $0.fill?.isFootage == true }?.why ?? file) }
        }
        for file in Set(t.guestFiles).sorted() where guests[file] == nil { missing.append(file) }
        // One voice file each, and the video they sent if there is one.
        let theirs = Set(t.guestFiles).sorted().compactMap { guests[$0] }
        var seen: Set<URL> = []
        all = all.filter { seen.insert($0.movie).inserted }
        // Two cameras can call their clips the same. Each needs a name of its own in the folder.
        var names: [URL: String] = [:], taken: Set<String> = []
        for m in all.filter({ !$0.isFootage }) + theirs + all.filter(\.isFootage) {
            var name = m.movie.lastPathComponent, n = 2
            while m.isFootage, taken.contains(name.lowercased()) {
                name = "\(m.movie.deletingPathExtension().lastPathComponent)-\(n).\(m.movie.pathExtension)"
                n += 1
            }
            taken.insert(name.lowercased())
            names[m.movie] = name
        }
        func source(_ url: URL, _ length: Double, _ size: CGSize = .zero, sound: Bool = false) -> RawPackage.Source {
            .init(file: url.lastPathComponent, url: url, length: length, width: Int(abs(size.width)), height: Int(abs(size.height)), hasSound: sound)
        }
        func audio(_ m: EditMedia) -> String? { m.wav?.lastPathComponent }
        let pieces = self.pieces(t), audible = t.audible(pieces, in: length)
        var parts: [RawPackage.Part] = [], at = 0.0
        for piece in pieces {
            let from = piece.fill.flatMap { fills[$0.file] } ?? self
            for (m, r) in (piece.fill?.parts ?? [piece.span]).flatMap({ from.files(in: $0) }) {
                let layouts = m?.layouts(t).sources(in: r) ?? [(0, r)]
                let runs = layouts.flatMap { source, r -> [(Int, Timeline.Range, Shot?)] in m.map { shots(t, of: $0, in: r).map { (source, $0.range, $0) } } ?? [(source, r, nil)] }
                // Camera 2 is a clip of its own where its card shows.
                let seconds = m.map { secondShots(t, of: $0, in: r) } ?? []
                let people = t.guests ?? []
                // Nor does a part go past where one of a guest's files starts or ends.
                let theirs = m.map { m in people.flatMap { guestVoice($0, of: m, in: r) + guestShots($0, t, of: m, in: r) } } ?? []
                for (source, r, shot, two) in runs.flatMap({ source, r, shot in Self.split(r, by: seconds).flatMap { r, two in Self.split(r, by: theirs).map { (source, $0.0, shot, two) } } }) {
                    // A monitor's file can be another one partway through.
                    let beside = m.map { m in m.monitors.indices.map { i in m.layouts(t).sources(in: r, of: i + 1) } } ?? []
                    let marks = Set([r.start, r.end] + beside.flatMap { $0.map(\.range.start) }).sorted()
                    for r in zip(marks, marks.dropFirst()).map({ Timeline.Range(start: $0, end: $1) }) {
                    let shift = r.start - at
                    let screen = m.flatMap { $0.screens.indices.contains(source) ? $0.screens[source] : nil }
                    func here(_ audible: [Timeline.Range]) -> [Timeline.Range] {
                        audible.compactMap { h in
                            let a = max(h.start, at), b = min(h.end, at + r.length)
                            return b > a ? .init(start: a + shift, end: b + shift) : nil
                        }
                    }
                    let heard = here(audible)
                    let voice: EditMedia? = shot?.sound == true ? shot?.media : m
                    var part = RawPackage.Part(
                        video: shot.flatMap { names[$0.media.movie] } ?? "", audio: voice.flatMap(audio), screen: screen?.url.lastPathComponent,
                        start: r.start, end: r.end, at: at, heard: heard)
                    if let shot, shot.shift != 0 {
                        part.videoShift = shot.shift
                        if shot.sound { part.audioShift = shot.shift }
                    }
                    if let m, !m.monitors.isEmpty {
                        part.monitors = m.monitors.indices.map { i in
                            let file = beside[i].last { $0.range.start <= r.start }?.source ?? 0, all = m.files(of: i + 1)
                            return all.indices.contains(file) ? all[file].flatMap { $0.range.end.seconds > r.start ? $0.url.lastPathComponent : nil } : nil
                        }
                    }
                    if let two {
                        part.camera2 = two.media.movie.lastPathComponent
                        if two.shift != 0 { part.camera2Shift = two.shift }
                    }
                    if let m {
                        let all = people.compactMap { g -> RawPackage.GuestPart? in
                            let voice = guestVoice(g, of: m, in: r).first, shot = guestShots(g, t, of: m, in: r).first
                            guard voice != nil || shot != nil else { return nil }
                            return .init(id: g.id, name: g.name, audio: voice.flatMap { audio($0.media) }, audioShift: voice.flatMap { $0.shift == 0 ? nil : $0.shift },
                                         heard: voice == nil ? [] : here(self.audible(g, t, pieces)), video: shot?.media.movie.lastPathComponent, videoShift: shot.flatMap { $0.shift == 0 ? nil : $0.shift })
                        }
                        if !all.isEmpty { part.guests = all }
                    }
                    parts.append(part)
                    at += r.length
                    }
                }
            }
        }
        var package = RawPackage(
            // The camera's frame, as without a room: the recordings go as they are, and the room is a folder beside them.
            name: name, title: title, fps: Double(base(t).fps), size: frameSize(t, room: false),
            videos: (all + theirs.filter(\.hasPicture)).map { m in
                var one = source(m.movie, m.ownLength, m.size.applying(m.transform), sound: m.hasVoice)
                one.file = names[m.movie] ?? one.file
                return one
            },
            audios: (all + theirs).compactMap { m in m.wav.map { source($0, m.ownLength) } },
            screens: all.flatMap { ($0.screens + $0.monitors.flatMap { $0 }).compactMap { $0 } }.map { source($0.url, $0.range.end.seconds, $0.size) },
            parts: parts, edit: t, transcript: words.map { RawPackage.transcript($0, t, pieces, host: host) }, missing: missing,
            notes: t.placedNotes(in: length, files: Set(fills.keys), minimum: kit.minimumNoteLength), general: kit.exportedGeneral(t), kit: kit, fileTitle: fileTitle,
            pointers: all.filter { !$0.isFootage }.flatMap { PointerTrack.files(for: $0.movie) },
            chats: all.filter { !$0.isFootage }.compactMap { one in ChatTrack.load(for: one.movie)?.open.map { (ChatTrack.url(for: one.movie), $0) } },
            coveredKeys: !keys.isEmpty)
        package.spoken = words.map { RawPackage.spoken($0, t, pieces, host: host) } ?? []
        return package
    }
}
