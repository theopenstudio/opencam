import AVFoundation

/// The clock of the take that is recording.
///
/// A capture session keeps time with one of its devices, mostly the mic. When that one is unplugged the session goes on with another clock,
/// which can say any other time, or its clock stands still. A take has one timeline, so this goes on counting where it was, with the Mac's own clock
/// for the moment in between. As long as the session keeps its clock, every time is passed on untouched. Any thread.
final class TakeClock {
    /// One clock there is: what it is, what it says, and a time on another clock as this one says it.
    struct Source {
        let id: AnyObject
        let now: () -> CMTime
        let convert: (CMTime, CMClock) -> CMTime

        static func of(_ clock: CMClock) -> Source {
            Source(id: clock, now: { clock.time }, convert: { CMSyncConvertTime($0, from: $1, to: clock) })
        }
    }

    /// Further off than this, a time is not on the clock it was thought to be on.
    static let near = 1.0
    /// A clock is looked at again after this long.
    static let every = 0.5

    private let lock = NSLock()
    private let current: () -> Source
    private let host: Source
    private var on: Source?
    /// Added to what the clock says. Zero until the first change.
    private var offset = CMTime.zero
    private var bridged = false
    private var last = (at: CMTime.zero, host: CMTime.zero)
    /// This one stood still, so it is not gone back to.
    private var stopped: AnyObject?

    /// `current`: the clock the session has now.
    init(host: Source = .of(CMClockGetHostTimeClock()), current: @escaping () -> Source) { (self.host, self.current) = (host, current) }

    /// A take begins: from here on its time only goes forward.
    func begin() {
        let source = current()
        lock.withLock {
            (on, offset, bridged, stopped) = (source, .zero, false, nil)
            last = (source.now(), host.now())
        }
    }

    func end() { lock.withLock { on = nil } }

    /// Another clock took over at some time in this take.
    var isBridged: Bool { lock.withLock { bridged } }

    /// The time now. Between takes it is just what the session's clock says.
    var now: CMTime {
        let source = current()
        return lock.withLock { read(source) }
    }

    private func read(_ source: Source) -> CMTime {
        guard let was = on else { return source.now() }
        let h = host.now(), since = h - last.host, expected = last.at + since
        if source.id !== was.id, source.id !== stopped { return move(to: source, at: expected, h) }
        let t = was.now() + offset
        guard since.seconds >= Self.every else { return t }
        let went = (t - last.at).seconds
        // It stands still, or it began again from somewhere else.
        if went < since.seconds / 2 || went > since.seconds + Self.near {
            if abs(went) < 0.05, was.id !== host.id { stopped = was.id; return move(to: host, at: expected, h) }
            return move(to: was, at: expected, h)
        }
        last = (t, h)
        return t
    }

    private func move(to source: Source, at time: CMTime, _ h: CMTime) -> CMTime {
        (on, bridged) = (source, true)
        offset = time - source.now()
        last = (time, h)
        return time
    }

    /// The time of a picture or of sound, on the take's clock.
    func take(_ t: CMTime) -> CMTime { settle { _ in t } arrived: { self.host.now() } }

    /// A time on another clock than the session's, on the take's clock.
    func take(_ t: CMTime, from clock: CMClock) -> CMTime {
        settle { $0.convert(t, clock) } arrived: { self.host.convert(t, clock) }
    }

    /// As it is while the clocks agree. When it is far from what it should be, the clock may have changed: that is looked at,
    /// and what still doesn't fit gets the time it arrived.
    private func settle(_ time: (Source) -> CMTime, arrived: () -> CMTime) -> CMTime {
        func now() -> (time: CMTime, fits: Bool, bridged: Bool, expected: CMTime)? {
            lock.withLock {
                guard let on else { return nil }
                let t = time(on) + offset, expected = last.at + (arrived() - last.host)
                return (t, t.isValid && abs((t - expected).seconds) <= Self.near, bridged, expected)
            }
        }
        guard let first = now() else { return time(current()) }
        if first.fits { return first.time }
        _ = self.now
        guard let second = now() else { return first.time }
        return second.fits || !second.bridged ? second.time : second.expected
    }
}
