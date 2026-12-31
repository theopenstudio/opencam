import Foundation

extension OverlayPlanner {
    package struct Graphic: Decodable, Sendable {
        package struct Message: Decodable, Sendable {
            package let at: Double
            package let text: String
            package let color: String
            package let speaker: String?
        }
        package let duration: Double
        package let messages: [Message]

        package func validate() throws {
            guard (0.1...180).contains(duration), (1...120).contains(messages.count),
                  messages.allSatisfy({
                      $0.at.isFinite && $0.at >= 0 && $0.at < duration && ["red", "blue"].contains($0.color)
                      && ($0.speaker?.utf16.count ?? 0) <= 40
                      && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.utf16.count <= 220
                  }),
                  zip(messages, messages.dropFirst()).allSatisfy({ pair in pair.0.at <= pair.1.at }) else {
                throw JobTrouble("A chat graphic needs 1 to 120 short red or blue messages in chronological order, inside a clip of at most 180 seconds.")
            }
        }
    }

    struct GifRequest: Decodable { let words: String?, url: String? }
    struct GifResult: Decodable { let url: String }
    struct LayerResult: Decodable {
        struct Layer: Decodable {
            struct Asset: Decodable { let job: String?, file: String }
            let by: String?, kind: String?, asset: Asset?
        }
        let layers: [Layer]
    }
    struct Cut: Codable {
        let firstLine: Int?, lastLine: Int?, firstWord: Int?, lastWord: Int?
        let start: Double?, end: Double?
        let reason: String

        enum CodingKeys: String, CodingKey {
            case firstLine = "first_line", lastLine = "last_line", firstWord = "first_word", lastWord = "last_word"
            case start, end, reason
        }

        var valid: Bool {
            guard !reason.isEmpty, (1...10).contains(reason.split(whereSeparator: \.isWhitespace).count) else { return false }
            let lines = firstLine != nil || lastLine != nil
            let words = firstWord != nil || lastWord != nil
            let seconds = start != nil || end != nil
            switch (lines, words, seconds) {
            case (true, false, false):
                guard let firstLine else { return false }
                return firstLine >= 0 && (lastLine ?? firstLine) >= firstLine
            case (false, true, false):
                guard let firstWord else { return false }
                return firstWord >= 0 && (lastWord ?? firstWord) >= firstWord
            case (false, false, true):
                guard let start, let end else { return false }
                return start.isFinite && end.isFinite && start >= 0 && end > start
            default: return false
            }
        }
    }

    static func safeAsset(_ file: String) -> Bool {
        !file.isEmpty && file.count <= 200 && file.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && !$0.hasPrefix(".") && $0.allSatisfy { c in
                c.isASCII && (c.isLetter || c.isNumber || "-_.".contains(c))
            }
        }
    }
}
