import Foundation

/// Where the pointer was during a take and what was clicked, beside the take as `<take>.pointer.json`, so zooms and highlights can be made later.
/// The pointer is in the screen's video too. Only what is over a recorded monitor is here: never a key, a text or a window's name. See docs/FORMAT.md.
///
/// While the take records, the same things are added one line at a time to `<take>.pointer.log`, so a crash loses a second at the most.
package struct PointerTrack: Codable, Equatable {
    package static let schemaName = "freethecam.pointer/1"
    /// A sample this close to the next one is moving, and between them it is in between. Further apart, it stood still.
    static let still = 0.1

    /// A monitor that was recorded, from when to when. Its number is that of `CardSource.screen`.
    package struct Screen: Codable, Equatable {
        package var n: Int
        package var from: Double, to: Double
        /// In points.
        package var w: Double, h: Double
        package init(n: Int, from: Double, to: Double, w: Double, h: Double) { (self.n, self.from, self.to, self.w, self.h) = (n, from, to, w, h) }
    }

    /// Parallel arrays, because an hour has many samples. `n` of -1: the pointer left every recorded monitor.
    package struct Moves: Codable, Equatable {
        package var t: [Double] = [], n: [Int] = [], x: [Double] = [], y: [Double] = []
        package init() {}
    }

    package enum Button: Int, Codable { case left = 0, right, other }

    /// A button down or up, or a whole burst of scrolling.
    package struct Event: Codable, Equatable {
        package enum Kind: String, Codable { case down, up, scroll }
        package var t: Double
        package var k: Kind
        package var n: Int
        package var x: Double, y: Double
        /// Of down and up: which button, and 2 for a double click.
        package var b: Button?
        package var c: Int?
        /// Of a scroll.
        package var dx: Double?, dy: Double?
        package init(t: Double, k: Kind, n: Int, x: Double, y: Double, b: Button? = nil, c: Int? = nil, dx: Double? = nil, dy: Double? = nil) {
            (self.t, self.k, self.n, self.x, self.y, self.b, self.c, self.dx, self.dy) = (t, k, n, x, y, b, c, dx, dy)
        }
    }

    package var schema = schemaName
    package var screens: [Screen] = []
    package var moves = Moves()
    package var events: [Event] = []
    package init() {}

    // MARK: Looking things up

    package struct Position: Equatable { package let screen: Int, x: Double, y: Double }

    /// Where the pointer was. nil: not on a recorded monitor, or before it was seen on one.
    package func position(at t: Double) -> Position? {
        var low = 0, high = min(moves.t.count, moves.n.count, moves.x.count, moves.y.count)
        let count = high
        while low < high {
            let mid = (low + high) / 2
            if moves.t[mid] <= t { low = mid + 1 } else { high = mid }
        }
        let i = low - 1
        guard i >= 0, moves.n[i] >= 0, screens.contains(where: { $0.n == moves.n[i] && t >= $0.from - 0.001 && t <= $0.to + 0.001 }) else { return nil }
        var x = moves.x[i], y = moves.y[i]
        if i + 1 < count, moves.n[i + 1] == moves.n[i] {
            let gap = moves.t[i + 1] - moves.t[i]
            if gap > 0, gap <= Self.still {
                let k = (t - moves.t[i]) / gap
                x += (moves.x[i + 1] - x) * k
                y += (moves.y[i + 1] - y) * k
            }
        }
        return Position(screen: moves.n[i], x: x, y: y)
    }

    package struct Click: Equatable {
        package let button: Button, count: Int
        /// In another place than `down`: it was a drag.
        package let down: Event, up: Event
    }

    /// Each down with the up of the same button. One without the other is left out.
    package var clicks: [Click] {
        var held: [Button: Event] = [:], out: [Click] = []
        for e in events {
            guard let b = e.b else { continue }
            if e.k == .down { held[b] = e } else if e.k == .up, let down = held.removeValue(forKey: b) {
                out.append(Click(button: b, count: down.c ?? 1, down: down, up: e))
            }
        }
        return out
    }

    package func clicks(in range: ClosedRange<Double>) -> [Click] { clicks.filter { range.contains($0.down.t) } }

    // MARK: Files

    package static func url(for movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("pointer.json") }
    package static func log(for movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("pointer.log") }
    /// The ones there are, for copying and counting.
    package static func files(for movie: URL) -> [URL] { [url(for: movie), log(for: movie)].filter { FileManager.default.fileExists(atPath: $0.path) } }

    /// nil: there is none, or it can't be read. A take never depends on it.
    package static func load(for movie: URL) -> PointerTrack? {
        if let data = try? Data(contentsOf: url(for: movie)) {
            let track = try? JSONDecoder().decode(PointerTrack.self, from: data)
            return track?.schema == schemaName ? track : nil
        }
        return (try? Data(contentsOf: log(for: movie))).map { PointerTrack(log: String(decoding: $0, as: UTF8.self)) }
    }

    /// Whole or not at all, and never over one that is there.
    package func save(for movie: URL) throws {
        let url = Self.url(for: movie), half = SafeFile.journal(url)
        try? FileManager.default.removeItem(at: half)
        try JSONEncoder().encode(self).write(to: half, options: .atomic)
        try FileManager.default.moveItem(at: half, to: url)
    }

    /// Ends it where the video ends: nothing after that, and every monitor closed there.
    package mutating func end(at end: Double) {
        let end = Self.ms(end)
        screens.removeAll { $0.from >= end }
        for i in screens.indices { screens[i].to = min(screens[i].to, end) }
        while let t = moves.t.last, t > end {
            moves.t.removeLast(); moves.n.removeLast(); moves.x.removeLast(); moves.y.removeLast()
        }
        events.removeAll { $0.t > end }
        // A scroll is written when it is over, so it can come after what happened during it.
        events.sort { $0.t < $1.t }
    }

    /// A take that was cut short gets its file from what was written while it recorded.
    package static func mend(for movie: URL, end: Double) {
        let log = log(for: movie)
        guard FileManager.default.fileExists(atPath: log.path) else { return }
        if !FileManager.default.fileExists(atPath: url(for: movie).path) {
            guard var track = load(for: movie) else { return }
            if !track.screens.isEmpty {
                track.end(at: end)
                guard (try? track.save(for: movie)) != nil else { return }
            }
        }
        try? FileManager.default.removeItem(at: log)
    }

    // MARK: The log

    package static func ms(_ t: Double) -> Double { (t * 1000).rounded() / 1000 }
    package static func part(_ v: Double) -> Double { (v * 10000).rounded() / 10000 }

    /// One thing that happened. Each is a line of the log.
    package enum Entry {
        case opened(Screen)
        case closed(n: Int, at: Double)
        case moved(t: Double, n: Int, x: Double, y: Double)
        case event(Event)

        package var line: String {
            switch self {
            case let .opened(s): "s \(s.n) \(s.from) \(s.w) \(s.h)\n"
            case let .closed(n, t): "e \(n) \(t)\n"
            case let .moved(t, n, x, y): "m \(t) \(n) \(x) \(y)\n"
            case let .event(e): "c \(e.t) \(e.k.rawValue) \(e.n) \(e.x) \(e.y) \(e.b?.rawValue ?? 0) \(e.c ?? 0) \(e.dx ?? 0) \(e.dy ?? 0)\n"
            }
        }
    }

    package mutating func add(_ entry: Entry) {
        switch entry {
        case let .opened(s):
            screens.append(s)
        case let .closed(n, t):
            if let i = screens.lastIndex(where: { $0.n == n }) { screens[i].to = t }
        case let .moved(t, n, x, y):
            moves.t.append(t); moves.n.append(n); moves.x.append(x); moves.y.append(y)
        case let .event(e):
            events.append(e)
        }
    }

    /// What a log says. A last line that was cut off is not read. A monitor still open lasts to the last thing that happened.
    init(log: String) {
        var open: Set<Int> = [], last = 0.0
        for line in log.split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
            let w = line.split(separator: " ")
            func d(_ i: Int) -> Double? { w.indices.contains(i) ? Double(w[i]) : nil }
            func n(_ i: Int) -> Int? { w.indices.contains(i) ? Int(w[i]) : nil }
            switch w.first {
            case "s":
                guard let number = n(1), let from = d(2), let width = d(3), let height = d(4) else { continue }
                add(.opened(Screen(n: number, from: from, to: from, w: width, h: height)))
                open.insert(number)
                last = max(last, from)
            case "e":
                guard let number = n(1), let t = d(2) else { continue }
                add(.closed(n: number, at: t))
                open.remove(number)
                last = max(last, t)
            case "m":
                guard let t = d(1), let number = n(2), let x = d(3), let y = d(4) else { continue }
                add(.moved(t: t, n: number, x: x, y: y))
                last = max(last, t)
            case "c":
                guard w.count == 10, let t = d(1), let kind = Event.Kind(rawValue: String(w[2])), let number = n(3), let x = d(4), let y = d(5) else { continue }
                var e = Event(t: t, k: kind, n: number, x: x, y: y)
                if kind == .scroll { (e.dx, e.dy) = (d(8), d(9)) } else { (e.b, e.c) = (n(6).flatMap(Button.init), n(7)) }
                add(.event(e))
                last = max(last, t)
            default: continue
            }
        }
        for number in open { add(.closed(n: number, at: last)) }
        events.sort { $0.t < $1.t }
    }
}
