import CoreGraphics
import Foundation

/// A key, a password or a code that shows in a screen's picture. What it says is never kept: only what it is, when and where it shows, and what the person chose.
/// Times are seconds in the screen's own file, places are fractions of that file's picture from the top left. So it stays right in every layout.
package struct FoundKey: Codable, Equatable, Identifiable {
    package enum Kind: String, Codable, CaseIterable {
        case key, token, code, card, password, link, privateKey, other

        /// One from a newer OpenCam is still covered.
        package init(from decoder: Decoder) throws { self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other }
    }

    package enum Choice: String, Codable { case cover, show }

    /// One time it shows.
    package struct Span: Codable, Equatable {
        package var start: Double, end: Double
        /// Where it is. In between, it glides.
        package var places: [Blur.Key]

        package init(start: Double, end: Double, places: [Blur.Key]) { (self.start, self.end, self.places) = (start, end, places) }

        package func covers(_ t: Double) -> Bool { t >= start - 0.001 && t < end + 0.001 }

        package func box(at t: Double) -> Blur.Box? {
            guard let first = places.first, let last = places.last else { return nil }
            guard t > first.at else { return first.box }
            guard let i = places.firstIndex(where: { $0.at >= t }), i > 0 else { return last.box }
            let a = places[i - 1], b = places[i]
            return a.box.mixed(with: b.box, (t - a.at) / max(b.at - a.at, 0.0001))
        }
    }

    package var id = UUID()
    package var kind: Kind
    /// In a few words, for the list: "Stripe key". Never what it says.
    package var name: String
    package var sure: Bool
    /// nil: one that is sure is covered, and one that isn't is asked about.
    package var choice: Choice?
    package var spans: [Span]
    /// Made bigger or smaller by hand: 1 is as found.
    package var grown: Double?

    package init(kind: Kind, name: String, sure: Bool, spans: [Span], choice: Choice? = nil) {
        (self.kind, self.name, self.sure, self.spans, self.choice) = (kind, name, sure, spans, choice)
    }

    package var isCovered: Bool { choice == .cover || choice == nil && sure }
    package var asks: Bool { choice == nil && !sure }

    /// What to cover at `t`, with the size set by hand.
    package func box(at t: Double) -> Blur.Box? {
        guard let b = spans.first(where: { $0.covers(t) })?.box(at: t) else { return nil }
        guard let k = grown, k != 1 else { return b }
        let dw = b.width * (k - 1), dh = b.height * (k - 1)
        return .init(x: b.x - dw / 2, y: b.y - dh / 2, width: b.width + dw, height: b.height + dh)
    }
}

/// What was found in each screen file of a take, by file name. New in 1.131.
package struct KeysFound: Codable, Equatable {
    /// A better look later looks again at what an older one saw.
    package static let version = 1

    package struct Looked: Codable, Equatable {
        package var version: Int
        package var found: [FoundKey]

        package init(_ found: [FoundKey], version: Int = KeysFound.version) { (self.found, self.version) = (found, version) }
    }

    package var files: [String: Looked] = [:]

    package init(files: [String: Looked] = [:]) { self.files = files }

    /// Another look at a file. What was chosen stays with what is in the same place at the same time.
    package mutating func put(_ found: [FoundKey], for file: String) {
        let old = (files[file]?.found ?? []).filter { $0.choice != nil || $0.grown != nil }
        files[file] = Looked(found.map { new in
            guard let was = old.first(where: { $0.isSame(as: new) }) else { return new }
            var new = new
            (new.id, new.choice, new.grown) = (was.id, was.choice, was.grown)
            return new
        })
    }
}

private extension FoundKey {
    /// In the same place at one moment both show.
    func isSame(as b: FoundKey) -> Bool {
        for x in spans { for y in b.spans {
            let from = max(x.start, y.start), to = min(x.end, y.end)
            guard to > from, let p = x.box(at: (from + to) / 2), let q = y.box(at: (from + to) / 2) else { continue }
            let r = CGRect(x: p.x, y: p.y, width: p.width, height: p.height), s = CGRect(x: q.x, y: q.y, width: q.width, height: q.height), both = r.intersection(s)
            if !both.isNull, both.width * both.height > 0.5 * min(r.width * r.height, s.width * s.height) { return true }
        } }
        return false
    }
}
