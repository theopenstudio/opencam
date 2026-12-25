import Foundation

/// An emoji somebody sent while recording. It is on nobody's recording: after Stop it is a picture layer, to move or delete.
package struct Reaction: Codable, Equatable {
    /// Seconds in the recording.
    package var at: Double
    package var emoji: String
    /// Who sent it. nil: you.
    package var from: String?

    package init(at: Double, emoji: String, from: String? = nil) { (self.at, self.emoji, self.from) = (at, emoji, from) }

    /// What can be sent. The same list is in Web/src/core/protocol.ts.
    package static let all = ["👍", "👏", "😂", "❤️", "🎉", "🔥"]
    package static let seconds = 2.5

    /// Where the `n`th one is: along the bottom left, so several at once are side by side.
    package static func box(_ n: Int) -> Layer.Box { .init(x: 0.04 + Double(n % 5) * 0.075, y: 0.78, width: 0.07, height: 0.14) }
}

extension Timeline {
    /// `file` has the asset of each emoji. Doing it again adds nothing twice.
    package mutating func addReactions(_ all: [Reaction], length: Double, file: (String) -> Layer.Asset?) {
        var layers = layers ?? []
        for (n, r) in all.enumerated() {
            let id = "reaction-\(Int((r.at * 1000).rounded()))-\(n)", end = min(r.at + Reaction.seconds, length)
            guard end - r.at >= Layer.shortest, !layers.contains(where: { $0.id == id }), let asset = file(r.emoji) else { continue }
            var l = Layer(.picture, start: r.at, end: end, id: id)
            (l.asset, l.name, l.box, l.enter) = (asset, r.from.map { "\(r.emoji) \($0)" } ?? r.emoji, Reaction.box(n), .pop)
            layers.append(l)
        }
        self.layers = layers
    }
}
