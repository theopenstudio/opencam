import Document
import Foundation

package enum Transcript {
    /// Something said that is probably not worth keeping.
    package struct Filler: Equatable, Identifiable {
        package var id: Int { words.lowerBound }
        package let words: Range<Int>
        /// Always filler, rather than a word that can also mean something.
        package let sure: Bool
    }

    /// Words share the time of the stretch they were heard in, by length.
    static func split(_ text: String, start: Double, end: Double) -> [Word] {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let total = parts.reduce(0) { $0 + $1.count }
        guard total > 0, end > start else { return [] }
        var at = start
        return parts.map { part in
            let length = (end - start) * Double(part.count) / Double(total)
            defer { at += length }
            return Word(text: part, start: at, end: at + length)
        }
    }

    /// Punctuation on its own joins the word before it.
    static func tidy(_ words: [Word]) -> [Word] {
        var out: [Word] = []
        for word in words.sorted(by: { $0.start < $1.start }) {
            if !word.text.contains(where: { $0.isLetter || $0.isNumber }), !out.isEmpty {
                out[out.count - 1].text += word.text
            } else {
                out.append(word)
            }
        }
        return out
    }

    static func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    package static func fillers(in words: [Word]) -> [Filler] {
        let sure: Set = ["um", "umm", "uh", "uhh", "uhm", "erm", "er", "hmm", "mm"]
        var out: [Filler] = []
        var i = 0
        while i < words.count {
            let word = plain(words[i].text)
            if sure.contains(word) {
                out.append(.init(words: i..<i + 1, sure: true))
            } else if word == "like" {
                out.append(.init(words: i..<i + 1, sure: false))
            } else if word == "you", i + 1 < words.count, plain(words[i + 1].text) == "know" {
                out.append(.init(words: i..<i + 2, sure: false))
                i += 1
            }
            i += 1
        }
        return out
    }

    /// The first word of each match, in order.
    package static func find(_ text: String, in words: [Word]) -> [Range<Int>] {
        let wanted = text.split(whereSeparator: \.isWhitespace).map { plain(String($0)) }.filter { !$0.isEmpty }
        guard !wanted.isEmpty, words.count >= wanted.count else { return [] }
        let all = words.map { plain($0.text) }
        return (0...words.count - wanted.count).filter { i in
            // The last word may still be being typed.
            wanted.indices.allSatisfy { $0 == wanted.count - 1 ? all[i + $0].hasPrefix(wanted[$0]) : all[i + $0] == wanted[$0] }
        }.map { $0..<$0 + wanted.count }
    }

    // MARK: Saved, so each recording is only listened to once

    /// Where the words heard are kept. In a test run, a temporary folder (see `Caches`).
    package nonisolated(unsafe) static var folder = Caches.folder

    static func cache(for wav: URL) -> URL {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: wav.path)[.size] as? NSNumber)?.int64Value ?? 0
        return folder.appendingPathComponent("\(wav.deletingPathExtension().lastPathComponent)-\(bytes)-words2.json")
    }

    package static func saved(for wav: URL) -> [Word]? {
        (try? Data(contentsOf: cache(for: wav))).flatMap { try? JSONDecoder().decode([Word].self, from: $0) }
    }

    package static let didSave = Notification.Name("OpenCam.transcriptSaved")

    package static func save(_ words: [Word], for wav: URL) {
        let url = cache(for: wav)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try JSONEncoder().encode(words).write(to: url, options: .atomic)
            NotificationCenter.default.post(name: didSave, object: wav)
        } catch { return }
    }
}
