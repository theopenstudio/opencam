import XCTest
@testable import Capture

/// The rules for a picture that changes size in the middle of a take. No camera.
final class PictureWatchTests: XCTestCase {
    private func run(_ w: inout PictureWatch, _ size: (Int, Int), from: Double, to: Double, step: Double = 0.5) -> [PictureWatch.Event] {
        var out: [PictureWatch.Event] = []
        var t = from
        while t <= to { out += w.update(size: (w: size.0, h: size.1), now: t); t += step }
        return out
    }

    func testSilentWhileNothingChanges() {
        var w = PictureWatch(native: (1920, 1440))
        XCTAssertEqual(run(&w, (1920, 1440), from: 0, to: 60), [])
        // A rotated picture, nothing arriving, and a pause (the same size keeps coming) are not changes.
        XCTAssertEqual(run(&w, (1440, 1920), from: 61, to: 70), [])
        XCTAssertEqual(w.update(size: (0, 0), now: 72), [])
    }

    func testOneOddFrameIsNotAChange() {
        var w = PictureWatch(native: (1920, 1440))
        XCTAssertEqual(w.update(size: (1280, 720), now: 10), [])
        XCTAssertEqual(w.update(size: (1920, 1440), now: 10.5), [])
        XCTAssertEqual(w.update(size: (1920, 1440), now: 11), [])
    }

    func testThreeTriesFourSecondsApartThenStops() {
        var w = PictureWatch(native: (1920, 1440))
        XCTAssertEqual(w.update(size: (1280, 720), now: 10), [])
        let first = w.update(size: (1280, 720), now: 11)
        XCTAssertEqual(first, [.changed(w: 1280, h: 720, smaller: true), .retry(number: 1)])
        XCTAssertEqual(w.update(size: (1280, 720), now: 14.5), [])
        XCTAssertEqual(w.update(size: (1280, 720), now: 15), [.retry(number: 2)])
        XCTAssertEqual(w.update(size: (1280, 720), now: 19), [.retry(number: 3)])
        XCTAssertEqual(run(&w, (1280, 720), from: 19.5, to: 120), [])
        XCTAssertEqual(w.tries, 3)
    }

    func testStopsWhenItIsBackAndSaysSo() {
        var w = PictureWatch(native: (1920, 1440))
        _ = run(&w, (1280, 720), from: 10, to: 15.5)
        XCTAssertEqual(w.update(size: (1920, 1440), now: 16), [.back(w: 1920, h: 1440)])
        XCTAssertEqual(run(&w, (1920, 1440), from: 16.5, to: 60), [])
    }

    func testTriesAreForTheWholeTake() {
        var w = PictureWatch(native: (1920, 1440))
        _ = run(&w, (1280, 720), from: 10, to: 19.5)
        XCTAssertEqual(w.tries, 3)
        _ = w.update(size: (1920, 1440), now: 20)
        // It happens again later: told again, no more tries.
        XCTAssertEqual(w.update(size: (1280, 720), now: 30), [])
        XCTAssertEqual(w.update(size: (1280, 720), now: 31), [.changed(w: 1280, h: 720, smaller: true)])
    }

    /// Between takes it is told the size that was asked for, not the one that arrives: a browser tab can have changed it already.
    func testSmallerThanAskedFromTheStart() {
        var w = PictureWatch(native: (3840, 2160))
        let events = run(&w, (1920, 1080), from: 0, to: 2)
        XCTAssertEqual(events, [.changed(w: 1920, h: 1080, smaller: true), .retry(number: 1)])
        XCTAssertEqual(run(&w, (3840, 2160), from: 2.5, to: 3), [.back(w: 3840, h: 2160)])
    }

    func testSilentWhenTheAppAskedForIt() {
        var w = PictureWatch(native: (1920, 1440))
        XCTAssertEqual(run(&w, (1280, 720), from: 0, to: 0).count, 0)
        for t in stride(from: 0.0, to: 20, by: 0.5) { XCTAssertEqual(w.update(size: (1280, 720), now: t, asked: (1280, 720)), []) }
    }

    /// The camera was off when the take began, so its size wasn't known yet.
    func testTheFirstPictureSetsTheSize() {
        var w = PictureWatch(native: (0, 0))
        XCTAssertEqual(run(&w, (0, 0), from: 0, to: 2), [])
        XCTAssertEqual(run(&w, (1920, 1440), from: 2.5, to: 9), [])
        _ = w.update(size: (1280, 720), now: 10)
        XCTAssertEqual(w.update(size: (1280, 720), now: 11), [.changed(w: 1280, h: 720, smaller: true), .retry(number: 1)])
    }

    func testTheWords() {
        XCTAssertEqual(PictureWatch.notice(w: 1280, h: 720, smaller: true, anotherApp: true), "Another app took the camera. Picture dropped to 1280 x 720. Still recording.")
        XCTAssertEqual(PictureWatch.notice(w: 1280, h: 720, smaller: true, anotherApp: false), "The camera's picture changed to 1280 x 720. Still recording.")
        XCTAssertEqual(PictureWatch.noteText(w: 1280, h: 720), "Camera changed to 1280 x 720")
    }
}
