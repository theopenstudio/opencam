import Foundation

/// Notices when the camera's picture isn't the size it should be, and when to try to put it back: in a take, and between takes.
///
/// Only the arriving size is watched. The app never changes the camera while a take runs, so a new size
/// is somebody else's doing (another app opened the same camera). A rotated picture, a pause and a resume
/// do not change the size. The engine feeds it twice a second, on the main thread. It holds no camera.
struct PictureWatch {
    typealias Size = (w: Int, h: Int)

    enum Event: Equatable {
        /// The picture has been another size for a moment. `smaller` is true when it has fewer pixels.
        case changed(w: Int, h: Int, smaller: Bool)
        /// Set the chosen format again.
        case retry(number: Int)
        /// The picture is the size of the take's file again.
        case back(w: Int, h: Int)
    }

    /// The most tries in one take.
    static let maxTries = 3
    /// Seconds a new size must last before it counts: one odd frame is not a change.
    static let settle = 1.0
    /// Seconds between tries, the first one included.
    static let spacing = 4.0

    private var native: Size
    private(set) var tries = 0
    private var differentSince: Double?
    private var lastTry: Double?
    private(set) var changed = false

    /// `native` is the size the take started at, which is the size of its file. (0, 0) when no picture has come yet: the first one sets it.
    init(native: Size) { self.native = native }

    /// Another size with the same pixels turned a quarter: a rotation, not a change.
    private func same(_ s: Size) -> Bool { (s.w == native.w && s.h == native.h) || (s.w == native.h && s.h == native.w) }

    /// `size` is what arrives now, (0, 0) when nothing does. `now` is any steady clock, in seconds.
    /// `asked` is a size the app itself just asked for: arriving at it is not a change.
    mutating func update(size: Size, now: Double, asked: Size? = nil) -> [Event] {
        guard size.w > 0, size.h > 0 else { return [] }
        if native.w == 0 { native = size }
        if same(size) || (asked.map { $0.w == size.w && $0.h == size.h } ?? false) {
            differentSince = nil
            guard changed else { return [] }
            changed = false
            lastTry = nil
            return [.back(w: size.w, h: size.h)]
        }
        let since = differentSince ?? now
        differentSince = since
        var out: [Event] = []
        if !changed {
            guard now - since >= Self.settle else { return [] }
            changed = true
            out.append(.changed(w: size.w, h: size.h, smaller: size.w * size.h < native.w * native.h))
        }
        if tries < Self.maxTries, lastTry.map({ now - $0 >= Self.spacing }) ?? true {
            tries += 1
            lastTry = now
            out.append(.retry(number: tries))
        }
        return out
    }

    /// The words on the recording bar. `anotherApp` only when macOS says another app has the camera.
    static func notice(w: Int, h: Int, smaller: Bool, anotherApp: Bool) -> String {
        let size = "\(w) x \(h)"
        let what = anotherApp
            ? (smaller ? "Another app took the camera. Picture dropped to \(size)." : "Another app took the camera. Picture changed to \(size).")
            : "The camera's picture changed to \(size)."
        return what + " Still recording."
    }

    /// The editor notes that mark it on the take's timeline.
    static func noteText(w: Int, h: Int) -> String { "Camera changed to \(w) x \(h)" }
    static func backText(w: Int, h: Int) -> String { "Camera back to \(w) x \(h)" }
}
