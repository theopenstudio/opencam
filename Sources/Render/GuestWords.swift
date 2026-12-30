import Document
import Foundation

extension EditMedia {
    /// What one guest said in `host`, which is this or one of its parts, in its time: from each file of theirs that plays there.
    /// `saved`: the words of a voice file, in the file's own time. The editor and the readable transcript both go through here.
    package func words(of g: Guest, in host: EditMedia, length: Double, _ saved: (URL) -> [Word]?) -> [Word] {
        guestVoice(g, of: host, in: .init(start: 0, end: length)).flatMap { shot -> [Word] in
            (EditMedia.wav(of: shot.media.movie).flatMap(saved) ?? []).compactMap { w in
                let start = w.start - shot.shift, end = w.end - shot.shift
                guard start >= shot.range.start, start < shot.range.end else { return nil }
                return Word(text: w.text, start: start, end: min(end, shot.range.end), who: g.id)
            }
        }
    }
}
