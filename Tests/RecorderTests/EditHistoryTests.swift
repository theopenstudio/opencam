import Document
import Foundation
@testable import Editing
@testable import Recorder
import XCTest

final class EditHistoryTests: XCTestCase {
    private func movie() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("REC_1.mov")
        try Data().write(to: file)
        return file
    }

    @MainActor
    func testSavedEditsUndoRedoAndReopening() throws {
        let movie = try movie()
        let take = TakeItem(name: "REC_1", movie: movie, title: "Test", date: Date(), length: 10, bytes: 0, width: 0, height: 0, marks: [], cuts: 0, stars: 0)
        let edit = EditorModel(take)
        defer { edit.close() }
        XCTAssertTrue(edit.editHistory.entries.isEmpty)

        edit.setVolume(0.5)
        edit.setVolume(0.5)
        edit.setVolume(0.3)
        edit.drag { $0.volume = 0.2 }
        edit.drag { $0.volume = 0.1 }
        edit.endDrag("Volume")
        XCTAssertEqual(edit.undo(), "Volume")
        XCTAssertEqual(edit.redo(), "Volume")

        let reopened = EditorModel(take)
        defer { reopened.close() }
        let entries = reopened.editHistory.entries
        XCTAssertEqual(entries.map(\.label), ["Volume", "Volume", "Volume", "Undo: Volume", "Redo: Volume"])
        XCTAssertEqual(entries.map(\.id), edit.editHistory.entries.map(\.id))
        XCTAssertEqual(reopened.editHistory.rows(compact: true).map(\.count), [1, 1, 3])
        XCTAssertEqual(reopened.editHistory.rows(compact: false).map(\.id), entries.reversed().map(\.id))
    }

    @MainActor
    func testOnlyAcceptedLiveLayersAppear() throws {
        let movie = try movie()
        let take = TakeItem(name: "REC_1", movie: movie, title: "Test", date: Date(), length: 10, bytes: 0, width: 0, height: 0, marks: [], cuts: 0, stars: 0)
        let edit = EditorModel(take)
        defer { edit.close() }
        edit.toggleVoice()

        let layer = Layer(.zoom, start: 1, end: 3, by: "job", id: "zoom")
        try edit.stageLiveLayers([layer])(false)
        XCTAssertEqual(edit.editHistory.entries.map(\.kind), [.edit])
        try edit.stageLiveLayers([layer])(true)
        let log = try EditHistory.load(for: movie)
        XCTAssertEqual(log.entries.map(\.kind), [.edit, .ai])
        XCTAssertEqual(log.entries.last?.name, "Live overlays")
    }

    func testAppendPreservesNewerOrUnreadableHistory() throws {
        let movie = try movie()
        let file = EditHistory.url(for: movie)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for contents in ["{", #"{"schema":"opencam.edit-history/2","entries":[]}"#] {
            let bytes = Data(contents.utf8)
            try bytes.write(to: file)
            XCTAssertThrowsError(try EditHistory.append([.init(name: "Volume", kind: .edit)], for: movie))
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }
}
