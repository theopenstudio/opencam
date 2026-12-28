import AVFoundation
import XCTest
@testable import Document
@testable import Render

/// Reads that stop their thread, started from tasks: none of them may hold one of the few threads the tasks share (ARI-1277).
final class BlockingReadTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("blocking-read-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    /// Far more reads of sound at once than there are cores. Read straight from the tasks, they all stop for good once every
    /// thread the tasks share is inside one, so this waits from outside them, with a limit.
    func testMoreSoundReadsThanCoresAllEnd() throws {
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 8)), in: dir)
        let count = ProcessInfo.processInfo.activeProcessorCount * 3
        let ended = expectation(description: "\(count) reads")
        ended.expectedFulfillmentCount = count
        for _ in 0..<count {
            Task.detached {
                do {
                    let heard = try await LineUp.loudness(of: wav)
                    XCTAssertEqual(Double(heard.count), 8 * LineUp.rate, accuracy: 20)
                } catch { XCTFail("\(error)") }
                ended.fulfill()
            }
        }
        wait(for: [ended], timeout: 120)
    }

    func testOnlyAFewRunAtOnceAndEachGivesItsOwnResult() async throws {
        let running = Tally()
        let results = try await withThrowingTaskGroup(of: Int.self) { group in
            for i in 0..<20 {
                group.addTask {
                    try await BlockingRead.run { _ in
                        running.start()
                        defer { running.stop() }
                        Thread.sleep(forTimeInterval: 0.02)
                        return i
                    }
                }
            }
            return try await group.reduce(into: [Int]()) { $0.append($1) }
        }
        XCTAssertEqual(results.sorted(), Array(0..<20))
        XCTAssertLessThanOrEqual(running.most, BlockingRead.most)
    }

    func testAnErrorComesBack() async {
        do {
            try await BlockingRead.run { _ in throw CocoaError(.fileReadCorruptFile) }
            XCTFail("no error")
        } catch { XCTAssertEqual((error as? CocoaError)?.code, .fileReadCorruptFile) }
    }

    func testCancellingTheTaskStopsAReadThatChecks() async {
        let started = expectation(description: "started")
        let task = Task {
            try await BlockingRead.run { check in
                started.fulfill()
                let limit = Date().addingTimeInterval(30)
                while Date() < limit {
                    try check()
                    Thread.sleep(forTimeInterval: 0.005)
                }
            }
        }
        await fulfillment(of: [started], timeout: 30)
        task.cancel()
        do {
            try await task.value
            XCTFail("it ran to the end")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    }

    func testAReadThatNeverChecksStillGivesItsResult() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await BlockingRead.run { _ in 7 }
        }
        let value = try await task.value
        XCTAssertEqual(value, 7)
    }

    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var now = 0
        private(set) var most = 0
        func start() { lock.withLock { now += 1; most = max(most, now) } }
        func stop() { lock.withLock { now -= 1 } }
    }
}
