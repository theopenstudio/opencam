import Document
import Editing
import Foundation
import XCTest

/// Run with TIMELINE_SPEED=1 swift test -c release --filter TimelineSpeedTests.
/// Time the editor's calculations in isolation. No files, camera or playback.
final class TimelineSpeedTests: XCTestCase {
    func testHalfHourTake() throws {
        guard ProcessInfo.processInfo.environment["TIMELINE_SPEED"] != nil else { throw XCTSkip("no TIMELINE_SPEED") }
        let words = (0..<4800).map { i -> Word in
            let start = Double(i) * 0.375
            return Word(text: "word", start: start, end: start + 0.25)
        }
        var edit = Timeline()
        for i in 0..<600 {
            let at = Double(i) * 3
            edit.cuts.append(.init(start: at + 1, end: at + 1.75, why: i % 3 == 0 ? "Pause" : "Cut", gone: i % 5 == 0))
        }
        let axis = edit.axis(in: 1800, hide: true)
        XCTAssertEqual(axis.total, 1350)
        var transcript = [Word](), crossed = [Word](), times = [Double](repeating: 0, count: 2400)
        median("Rebuild transcript") {
            transcript = edit.transcript(words, parts: [:])
        }
        median("Find crossed-out words") {
            let isCut = edit.wordCuts()
            crossed = words.filter(isCut)
        }
        let total = axis.total
        median("Map 2400 waveform positions") {
            for i in times.indices { times[i] = axis.time(Double(i) * total / Double(times.count)) }
        }
        XCTAssertEqual(transcript.count, 4640)
        XCTAssertEqual(crossed.count, 800)
        XCTAssertEqual(times[1200], 900)
        XCTAssertEqual(times.last, 1799.4375)
    }

    private func median(_ label: String, run: () -> Void) {
        let samples = (0..<7).map { _ in
            let start = DispatchTime.now().uptimeNanoseconds
            run()
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        }
        print(String(format: "%@ median over 7 runs, %.3f ms", label, samples.sorted()[3]))
    }
}
