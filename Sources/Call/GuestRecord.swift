import Foundation

/// A guest of a call, in one take: `guest.json` beside their pieces. Enough to line their recording up with the take again
/// after a crash or a quit, with nothing kept anywhere else.
package struct GuestRecord: Codable, Equatable {
    package var guest: String
    /// What they typed on the guest page.
    package var name: String
    package var room: String
    package var take: String
    /// The take's movie, once it's known.
    package var movie: String?
    /// OpenCam's own: each part of the take, and its clock.
    package var parts: [PartClock] = []
    /// Theirs: when each segment started on the Mac's clock, and what became of it.
    package var segments: [GuestSegment] = []

    package init(guest: String, name: String, room: String, take: String) {
        self.guest = guest
        self.name = name
        self.room = room
        self.take = take
    }

    package mutating func segment(_ part: Int, _ segment: Int, _ body: (inout GuestSegment) -> Void) {
        if let i = segments.firstIndex(where: { $0.part == part && $0.segment == segment }) {
            body(&segments[i])
        } else {
            var new = GuestSegment(part: part, segment: segment)
            body(&new)
            segments.append(new)
            segments.sort { ($0.part, $0.segment) < ($1.part, $1.segment) }
        }
    }
}

/// One stretch of a take, from Record or Resume to Pause or Stop. Guests record each part as a file of its own.
package struct PartClock: Codable, Equatable {
    package var part: Int
    /// Where it is in the take, in seconds. `end` once it stopped.
    package var start: Double
    package var end: Double?
    /// The Mac's clock minus the take's time while this part recorded, in seconds. nil until it was read.
    package var clock: Double?

    package init(part: Int, start: Double, end: Double? = nil, clock: Double? = nil) {
        self.part = part
        self.start = start
        self.end = end
        self.clock = clock
    }
}

/// One run of a guest's recorder. A part has one, or more when their page reloaded or rejoined in the middle.
package struct GuestSegment: Codable, Equatable {
    package var part: Int, segment: Int
    /// When it started, in seconds on the Mac's clock, give or take `error`.
    package var at: Double?, error: Double?
    package var mime: String?
    package var width: Int?, height: Int?
    /// The joined file, beside the pieces, and how long it plays.
    package var file: String?
    package var length: Double?
    /// The movie made of it in the project, once it is in the take.
    package var added: String?
    /// The call quality copy with this number, joined, and when it started, in seconds on the Mac's clock. Its segments are counted
    /// apart from the guest's own, so it can be of another stretch of the part.
    package var backup: String?
    package var backupAt: Double?

    package init(part: Int, segment: Int) {
        self.part = part
        self.segment = segment
    }
}

/// Where a guest's recording goes in the take, by the clock.
package enum GuestLineUp {
    /// A file's time is the take's time plus `offset`, for take times from `start` to `end`.
    package struct Place: Equatable {
        package var part: Int, segment: Int
        package var offset: Double, start: Double, end: Double
    }

    /// A segment that started at `at` on the Mac's clock in a part whose clock is `c` (Mac time minus take time) is at take time
    /// `at - c`, so its file is `c - at` later than the take. It lasts `length`, or until the part ends or the next segment starts.
    package static func places(_ parts: [PartClock], _ segments: [(part: Int, segment: Int, at: Double, length: Double)]) -> [Place] {
        var out: [Place] = []
        for s in segments.sorted(by: { ($0.part, $0.segment) < ($1.part, $1.segment) }) {
            guard let p = parts.first(where: { $0.part == s.part }), let c = p.clock, s.at.isFinite, s.length > 0 else { continue }
            let offset = c - s.at, from = s.at - c
            let next = segments.filter { $0.part == s.part && $0.segment > s.segment && $0.at.isFinite }.map { $0.at - c }.min()
            let start = max(p.start, from), end = min(p.end ?? .infinity, from + s.length, next ?? .infinity)
            guard end.isFinite, end > start else { continue }
            out.append(.init(part: s.part, segment: s.segment, offset: offset, start: start, end: end))
        }
        return out
    }
}
