import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder

/// Looking back on the recording bar.
final class BarTests: XCTestCase {
    func testSelectionGripPicksNearestVisibleEdge() {
        XCTAssertEqual(BarSelectionEdge.hit(101, left: 100, right: 106, width: 300), .left)
        XCTAssertEqual(BarSelectionEdge.hit(104, left: 100, right: 106, width: 300), .right)
        XCTAssertNil(BarSelectionEdge.hit(0, left: -4, right: 100, width: 300))
        XCTAssertNil(BarSelectionEdge.hit(130, left: 100, right: 106, width: 300))
    }

    func testSelectionEdgesStayInsideTakeAndKeepOppositeEdgeFixed() {
        XCTAssertEqual(BarSelectionEdge.left.resized(to: -30, anchor: 20, duration: 50), 0...20)
        XCTAssertEqual(BarSelectionEdge.right.resized(to: 80, anchor: 20, duration: 50), 20...50)
        XCTAssertEqual(BarSelectionEdge.left.resized(to: 30, anchor: 20, duration: 50), 19.99...20)
        XCTAssertEqual(BarSelectionEdge.right.resized(to: 10, anchor: 20, duration: 50), 20...20.01)
    }

    func testSelectionCanAutoscrollInEitherDirection() {
        XCTAssertEqual(BarSelectionEdge.scrollSpeed(at: 200, width: 400), 0)
        XCTAssertEqual(BarSelectionEdge.scrollSpeed(at: 20, width: 400), -270)
        XCTAssertEqual(BarSelectionEdge.scrollSpeed(at: 380, width: 400), 270)
        XCTAssertEqual(BarSelectionEdge.scrollSpeed(at: -100, width: 400), -540)
        XCTAssertEqual(BarSelectionEdge.scrollSpeed(at: 500, width: 400), 540)
    }

    func testAxisClosesUpCuts() {
        let a = BarAxis(cuts: [2...4, 6...7], length: 10, closed: true)
        XCTAssertEqual(a.length, 7)
        XCTAssertEqual(a.shown(5), 3)
        XCTAssertEqual(a.shown(3), 2)
        XCTAssertEqual(a.taken(3), 5)
        XCTAssertEqual(a.taken(2), 4)
        let open = BarAxis(cuts: [2...4], length: 10, closed: false)
        XCTAssertEqual(open.shown(5), 5)
        XCTAssertEqual(open.length, 10)
    }

    func testAllCut() {
        let a = BarAxis(cuts: [0...10], length: 10, closed: true)
        XCTAssertEqual(a.length, 0)
        XCTAssertEqual(a.shown(5), 0)
        XCTAssertEqual(a.taken(0), 10)
    }

    func testOverlappingCutsMerge() {
        let a = BarAxis(cuts: [3...5, 1...4, 5...6], length: 10, closed: true)
        XCTAssertEqual(a.length, 5)
        XCTAssertEqual(a.shown(8), 3)
        XCTAssertEqual(a.taken(1), 6)
    }

    func testShowCutsIsRemembered() {
        let key = "barShowCuts"
        let old = UserDefaults.standard.object(forKey: key)
        defer { if let old { UserDefaults.standard.set(old, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        UserDefaults.standard.removeObject(forKey: key)
        var bar = RecordingBar()
        XCTAssertTrue(bar.showCuts)
        bar.showCuts = false
        XCTAssertFalse(RecordingBar().showCuts)
    }

    func testFollowsAndScrolls() {
        var p = BarPlace()
        p.width = 404  // 10 seconds
        XCTAssertEqual(p.start(5), 0)
        XCTAssertEqual(p.start(100), 90)
        XCTAssertTrue(p.following)
        p.scroll(to: 30, 100)
        XCTAssertFalse(p.following)
        XCTAssertEqual(p.start(100), 30)
        XCTAssertEqual(p.start(500), 30, "stays while the take grows")
        p.scroll(to: -20, 100)
        XCTAssertEqual(p.start(100), 0)
        p.scroll(to: 95, 100)
        XCTAssertTrue(p.following, "all the way right follows again")
        p.scroll(to: 30, 100)
        p.live()
        XCTAssertEqual(p.start(200), 190)
    }

    func testZoom() {
        var p = BarPlace()
        p.width = 404
        p.showAll()
        for length in [10.0, 100, 3600] {
            XCTAssertEqual(p.start(length), 0)
            XCTAssertGreaterThanOrEqual(p.range(length).upperBound, length, "everything shows, however long it gets")
        }
        p.scroll(to: 50, 3600)
        XCTAssertTrue(p.whole)
        p.zoom(by: 4, 3600, around: 1800)
        XCTAssertFalse(p.whole)
        XCTAssertEqual((1800 - p.start(3600)) * p.perSecond(3600), 200, accuracy: 1, "what's under the mouse stays there")
        p.live()
        p.zoom(by: 2, 3600)
        XCTAssertTrue(p.following, "zooming at the end keeps following")
        for _ in 0..<40 { p.zoom(by: 1 / 1.6, 3600) }
        XCTAssertTrue(p.whole)
        for _ in 0..<40 { p.zoom(by: 1.6, 3600) }
        XCTAssertEqual(p.perSecond(3600), BarPlace.most)
        for v in [0.2, 0.5, 0.9] {
            p.slide(to: v, 600)
            XCTAssertEqual(p.slider(600), v, accuracy: 0.001)
        }
        p.slide(to: 0, 600)
        XCTAssertTrue(p.whole)
        p.live()
        XCTAssertEqual(p.perSecond(600), BarPlace.usual)
    }

    func testOldSentencesStay() {
        let old: [ClosedRange<Double>] = [0...10, 10...50, 50...95, 95...100]
        XCTAssertEqual(RecordingBar.join(old, [60...98, 98...101], from: 11), [0...10, 10...50, 50...95, 95...98, 98...101])
        // Nothing found for a while: the old ones aren't swallowed.
        XCTAssertEqual(RecordingBar.join(old, [0...140], from: 50), [0...10, 10...50, 50...95, 95...140])
        XCTAssertEqual(RecordingBar.join([], [0...5], from: 0), [0...5])
        // As it is called while recording for ten minutes.
        var all: [ClosedRange<Double>] = []
        for now in stride(from: 1.0, through: 600, by: 1) {
            let from = max(0, now - 90), first = (from / 7).rounded(.down) * 7
            all = RecordingBar.join(all, stride(from: first, to: now, by: 7).map { $0...min($0 + 7, now) }, from: from)
        }
        XCTAssertEqual(all.first?.lowerBound, 0)
        XCTAssertEqual(all.last?.upperBound, 600)
        for (a, b) in zip(all, all.dropFirst()) { XCTAssertEqual(a.upperBound, b.lowerBound, accuracy: 0.02) }
        XCTAssertLessThan(all.count, 100)
    }

    func testLongTakesStayLight() {
        let levels = (0..<72000).map { RecordingBar.Level(t: Double($0) / 20, db: $0 == 40001 ? -3 : -50) }
        let few = RecordingBar.fewer(levels)
        XCTAssertLessThanOrEqual(few.count, 1500)
        XCTAssertEqual(few.map(\.db).max(), -3)
        let c = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var bar = RecordingBar()
        for i in 0..<2400 { bar.add(.init(image: c.makeImage()!, t: Double(i) * 1.5)) }
        XCTAssertLessThanOrEqual(bar.pictures.count, 600)
        XCTAssertEqual(bar.pictures.first?.t, 0)
        XCTAssertEqual(bar.pictures.last?.t, 2399 * 1.5)
    }

    /// An old part, and Scrap still cuts the last sentence.
    func testCutOlderPart() {
        let s = TakeSession(info: .init(startedAt: Date(), movieFile: "a.mov", wavFile: "a.WAV", width: 1, height: 1, fps: 30, codec: "hevc", droppedFrames: 0, camera: "", mic: "", sampleRate: 48000), script: nil)
        for i in 0..<4000 { s.addLevel(i % 200 < 20 ? -70 : -20, at: Double(i) * 0.05) }
        let before = s.scrapSpan(at: 200, rule: .init())
        XCTAssertTrue(s.cut(12...20))
        XCTAssertFalse(s.cut(12...12))
        XCTAssertEqual(s.scrapSpan(at: 200, rule: .init()).start, before.start)
        XCTAssertNil(s.scrapSpan(at: 200, rule: .init()).again)
        XCTAssertEqual(s.marks.count, 1)
        XCTAssertEqual(s.sound(since: 0).count, 4000)
    }

    @MainActor func testPick() {
        let model = AppModel.shared, was = (model.clock.take, model.clock.bar)
        defer { (model.clock.take, model.clock.bar) = was }
        let s = TakeSession(info: .init(startedAt: Date(), movieFile: "a.mov", wavFile: "a.WAV", width: 1, height: 1, fps: 30, codec: "hevc", droppedFrames: 0, camera: "", mic: "", sampleRate: 48000), script: nil)
        model.clock.take = s.take(at: 30)
        model.clock.bar.sentences = [0...10, 10...30]
        model.pickOnBar(from: 4, to: 4)
        XCTAssertEqual(model.clock.bar.picked, 0...10)
        model.pickOnBar(from: 20, to: 8)
        XCTAssertEqual(model.clock.bar.picked, 8...20)
        model.pickOnBar(from: 25, to: 99)
        XCTAssertEqual(model.clock.bar.picked, 25...30)
        model.pickOnBar(from: 99, to: 99)
        XCTAssertNil(model.clock.bar.picked)
        model.pickOnBar(from: 50, to: 60)
    }

    func testReachBackStaysLive() {
        var p = BarPlace()
        p.width = 404                          // 10 seconds at the usual scale
        p.reach(back: 70, 100)
        XCTAssertTrue(p.following)
        XCTAssertLessThanOrEqual(p.start(100), 70)
        var q = BarPlace()
        q.width = 404
        q.reach(back: 95, 100)                 // already in view: nothing changes
        XCTAssertEqual(q, BarPlace(width: 404))
        XCTAssertEqual(q.start(100), 90, accuracy: 0.5)
        let was = p
        p.reach(back: 95, 100)                 // zoomed out already, and 95 is in view
        XCTAssertEqual(p, was)
    }
}
