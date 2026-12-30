import AppKit
import Foundation

/// Where the floating chat is, for one set of monitors. Kept as parts of the room there is, so it is never off a screen, and as it was once those monitors are back.
struct ChatPlace: Codable, Equatable {
    /// Its size when open.
    var width = ChatPlaces.start.width, height = ChatPlaces.start.height
    /// 0 and 1 are the edges. x from the left, y from the bottom.
    var x = 0.0, y = 0.5
    var monitor: UInt32 = 0
    var form = ChatForm.open
}

/// Open, a small ball, or put away until one of its buttons brings it back.
enum ChatForm: String, Codable { case open, small, away }

/// Only sums, so they are tested without a screen. In macOS's own places, from the bottom left.
enum ChatPlaces {
    static let start = CGSize(width: 320, height: 380), least = CGSize(width: 240, height: 200)
    static let ball = CGSize(width: 48, height: 48), peek = CGSize(width: 290, height: 172)

    /// The same monitors are the same set, in whatever order macOS lists them.
    static func set(_ all: [Monitor]) -> String { all.map(\.id).sorted().map(String.init).joined(separator: "-") }

    /// The monitor it was on, else the first.
    static func monitor(_ place: ChatPlace, _ all: [Monitor]) -> Monitor? { all.first { $0.id == place.monitor } ?? all.first }

    static func size(_ place: ChatPlace, peeking: Bool, in room: CGRect) -> CGSize {
        let most = CGSize(width: room.width - PillPlaces.margin * 2, height: room.height - PillPlaces.margin * 2)
        let want = place.form == .open ? CGSize(width: max(place.width, least.width), height: max(place.height, least.height)) : peeking ? peek : ball
        return CGSize(width: min(want.width, most.width), height: min(want.height, most.height))
    }

    /// The small one and a peek are inside where the open one is, at the same parts of the room, so it opens and folds where the mouse is.
    static func rect(_ place: ChatPlace, peeking: Bool = false, in all: [Monitor]) -> CGRect? {
        monitor(place, all).map { PillPlaces.placed(CGPoint(x: place.x, y: place.y), size(place, peeking: peeking, in: $0.room), in: $0.room) }
    }

    /// Let go at `rect`: on the monitor its middle is on, else the nearest one.
    static func dropped(_ place: ChatPlace, at rect: CGRect, in all: [Monitor]) -> ChatPlace {
        let p = CGPoint(x: rect.midX, y: rect.midY)
        func far(_ m: Monitor) -> Double { hypot(max(m.frame.minX - p.x, 0, p.x - m.frame.maxX), max(m.frame.minY - p.y, 0, p.y - m.frame.maxY)) }
        guard let on = all.min(by: { far($0) < far($1) }) else { return place }
        var new = place
        let at = PillPlaces.place(of: rect, in: on.room)
        (new.x, new.y, new.monitor) = (min(max(at.x, 0), 1), min(max(at.y, 0), 1), on.id)
        return new
    }

    /// An edge or a corner is pulled. x and y: -1 left or bottom, 1 right or top, 0 neither. The other side stays.
    static func resized(_ r: CGRect, _ x: Int, _ y: Int, by d: CGSize, in room: CGRect) -> CGRect {
        let inner = room.insetBy(dx: PillPlaces.margin, dy: PillPlaces.margin)
        var left = r.minX, right = r.maxX, low = r.minY, high = r.maxY
        if x < 0 { left = max(min(left + d.width, right - least.width), min(inner.minX, r.minX)) }
        if x > 0 { right = min(max(right + d.width, left + least.width), max(inner.maxX, r.maxX)) }
        if y < 0 { low = max(min(low + d.height, high - least.height), min(inner.minY, r.minY)) }
        if y > 0 { high = min(max(high + d.height, low + least.height), max(inner.maxY, r.maxY)) }
        return CGRect(x: left, y: low, width: right - left, height: high - low)
    }

    /// The edge or corner of `r` at `p`. nil: none.
    static func edge(_ p: CGPoint, of r: CGRect) -> (x: Int, y: Int)? {
        guard r.insetBy(dx: -4, dy: -4).contains(p) else { return nil }
        let side = 5.0, corner = 14.0
        func at(_ v: Double, _ a: Double, _ b: Double, _ near: Double) -> Int { v < a + near ? -1 : v > b - near ? 1 : 0 }
        let x = at(p.x, r.minX, r.maxX, side), y = at(p.y, r.minY, r.maxY, side)
        guard x != 0 || y != 0 else { return nil }
        return (at(p.x, r.minX, r.maxX, y != 0 ? corner : side), at(p.y, r.minY, r.maxY, x != 0 ? corner : side))
    }
}
