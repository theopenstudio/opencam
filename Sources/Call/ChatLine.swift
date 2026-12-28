import Foundation

/// One thing somebody wrote in the call's chat.
package struct ChatLine: Equatable, Identifiable {
    package let id = UUID()
    /// When it was written.
    package var at: Date
    /// nil: you.
    package var from: String?
    /// The one guest it is for. nil: everyone. A guest's own private line is only for you.
    package var to: String?
    /// The writer's name then, so it stays when they leave.
    package var name: String
    package var text: String
    /// Only for one person: `to`, or you.
    package var only: Bool

    package init(at: Date = Date(), from: String?, to: String?, name: String, text: String, only: Bool) {
        (self.at, self.from, self.to, self.name, self.text, self.only) = (at, from, to, name, text, only)
    }

    package static let most = 1000

    /// Plain text: no control characters, and none that turn the writing direction around. nil: nothing is left.
    package static func clean(_ text: String) -> String? {
        let bad = Set((0x00...0x09).map { UInt32($0) } + (0x0B...0x1F) + [0x7F] + (0x202A...0x202E) + (0x2066...0x2069))
        var out = String.UnicodeScalarView()
        for u in text.unicodeScalars { out.append(bad.contains(u.value) ? " " : u) }
        let words = String(out).trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : String(words.prefix(most))
    }
}
