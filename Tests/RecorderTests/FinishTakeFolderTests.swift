@testable import Document
@testable import Recorder
import XCTest

@MainActor
final class FinishTakeFolderTests: XCTestCase {
    func testOnlyScreenMediaMakesAnUnsortedSoloTakeSuggestScreenRecordings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("REC_1.mov")
        let model = AppModel(engine: PretendEngine())
        var take = TakeItem(name: "REC_1", movie: movie, wav: nil, project: nil, title: "Take",
                            date: .now, length: 7_200, bytes: 0, width: 1920, height: 1080,
                            marks: [], cuts: 0, stars: 0)

        XCTAssertNil(model.suggestedProject(for: take), "Length does not identify a live stream")
        try Data().write(to: SceneFile.screenURL(for: movie))
        XCTAssertNil(model.suggestedProject(for: take), "An empty screen file has no recording")

        // A later monitor can be the only screen that recorded, even if it is no longer shared.
        try Data([1]).write(to: SceneFile.monitorURL(for: movie, 2))
        XCTAssertEqual(model.suggestedProject(for: take), TakeLibrary.screenFolder)

        take.project = "Tutorials"
        XCTAssertNil(model.suggestedProject(for: take))
        take.project = nil
        take.podcast = true
        XCTAssertNil(model.suggestedProject(for: take), "Private calls keep their routing")
        take.podcast = false
        take.partOf = "REC_0"
        XCTAssertNil(model.suggestedProject(for: take))
        take.partOf = nil
        take.imported = true
        XCTAssertNil(model.suggestedProject(for: take))
    }

    func testScreenOnlyTakeDoesNotNeedASeparateScreenTrack() {
        let movie = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
        let take = TakeItem(name: "REC_1", movie: movie, wav: nil, project: nil, title: "Screen",
                            date: .now, length: 3, bytes: 0, width: 1920, height: 1080,
                            marks: [], cuts: 0, stars: 0, ofScreen: true)
        XCTAssertEqual(AppModel(engine: PretendEngine()).suggestedProject(for: take), TakeLibrary.screenFolder)
    }
}
