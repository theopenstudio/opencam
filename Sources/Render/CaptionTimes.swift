import Document

/// When each word of a caption is said, in the recording. The editor uses it to cut a caption at a word.
package enum CaptionTimes {
    /// One for each word: from the transcript, `said`, where the words are found in it, and otherwise by each word's share of the letters.
    package static func recorded(_ l: Layer, said: [Word]) -> [Double] {
        let count = CaptionSplit.words(l.words ?? "").count
        if let found = SpokenCaption.said(l, in: said), found.count == count { return found }
        let words = CaptionSplit.words(l.words ?? "")
        return SpokenCaption.guessed(words, length: l.length).map { l.start + $0 }
    }
}
