import Document
import Editing
import Render

/// Which layer is over which, and cutting a caption at a word. Both only change layers: the recording is never touched.
extension EditorModel {
    func restackLayer(_ id: String, _ move: Restack) {
        guard timeline.canRestack(id, move) else { return }
        change("\(move.title)") { $0.restack(id, move) }
    }

    /// When each word of a caption is said, in the recording.
    func captionTimes(_ l: Layer) -> [Double] { CaptionTimes.recorded(l, said: media?.said ?? []) }

    /// Cuts a caption in two before word `word`, where that word is said. Undo puts it back.
    func splitCaption(_ id: String, before word: Int) {
        guard let l = timeline.layer(id), l.kind == .caption else { return }
        let times = captionTimes(l)
        guard times.indices.contains(word) else { return }
        change("Split Caption") { $0.splitCaption(id, before: word, at: times[word]) }
    }

    /// Cuts the caption the playhead is in, between the word before it and the next one.
    func splitCaptionAtPlayhead(_ id: String) {
        guard let l = timeline.layer(id), l.kind == .caption else { return }
        let t = head.recorded
        guard let word = CaptionSplit.word(at: t, times: captionTimes(l)) else { return }
        change("Split Caption") { $0.splitCaption(id, before: word, at: t) }
    }

    /// Whether the playhead is in the caption, with a word said before it and one after.
    func canSplitCaptionAtPlayhead(_ id: String) -> Bool {
        guard let l = timeline.layer(id), l.kind == .caption, l.length >= 2 * Layer.shortest else { return false }
        let t = head.recorded
        return t > l.start + Layer.shortest && t < l.end - Layer.shortest && CaptionSplit.word(at: t, times: captionTimes(l)) != nil
    }

    /// Leaves one word out of a caption. The last word takes the caption with it.
    func removeCaptionWord(_ id: String, word: Int) {
        guard let l = timeline.layer(id), l.kind == .caption else { return }
        if CaptionSplit.words(l.words ?? "").count <= 1 { return deleteLayer(id) }
        change("Delete Word") { $0.removeCaptionWord(id, word: word) }
    }
}
