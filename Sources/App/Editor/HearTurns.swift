import Document
import Editing
import Foundation
import Render

extension Turns {
    /// For every recording a take's edit plays, in that recording's time. nil: there is only one person.
    package static func hear(_ edit: Edit, _ movie: URL) -> [String: [Turn]]? {
        guard let t = edit.timeline, let guests = t.guests, !guests.isEmpty else { return nil }
        let rate = EditMedia.peakRate
        var out: [String: [Turn]] = [:]
        for file in Set([movie.lastPathComponent] + (edit.more ?? []).map(\.file) + t.parts) {
            guard let url = EditMedia.find(file, near: movie) else { continue }
            var voices: [(who: String, peaks: [Float])] = [(Turn.me, (EditMedia.wav(of: url).flatMap { try? EditMedia.peaks(of: $0) }) ?? [])]
            for g in guests {
                var all: [Float] = []
                for p in g.voices[file] ?? [] {
                    guard let theirs = EditMedia.find(p.file, near: movie).flatMap({ EditMedia.wav(of: $0) }).flatMap({ try? EditMedia.peaks(of: $0) }) else { continue }
                    let shift = Int((p.offset * rate).rounded()), from = max(0, Int((p.start ?? 0) * rate), -shift), to = min(theirs.count - shift, p.end.map { Int($0 * rate) } ?? .max)
                    guard to > from else { continue }
                    if all.count < to { all += [Float](repeating: 0, count: to - all.count) }
                    for i in from..<to { all[i] = theirs[i + shift] }
                }
                voices.append((g.id, all))
            }
            out[file] = find(voices, rate: rate)
        }
        return out
    }
}
