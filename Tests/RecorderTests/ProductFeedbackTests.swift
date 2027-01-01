import XCTest
import SwiftUI
@testable import Recorder

@MainActor final class ProductFeedbackTests: XCTestCase {
    func testQueueAndResults() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try ProductFeedback.save("  Fix the button  ", category: "Bug", folder: folder)[0]
        XCTAssertEqual(first.text, "Fix the button")
        XCTAssertThrowsError(try ProductFeedback.save(" ", category: "Idea", folder: folder))
        let notes = try ProductFeedback.save("Another", category: "Idea", folder: folder)
        XCTAssertEqual(try ProductFeedback.read(folder).map(\.id), notes.map(\.id))
        XCTAssertEqual(Set(notes.map(\.id)).count, 2)
        try Data(#"{"schema":1,"notes":[{"id":"\#(first.id)","state":"done","version":"1.160"}]}"#.utf8)
            .write(to: folder.appending(path: "feedback-results.json"))
        XCTAssertEqual(ProductFeedback.Results.load(folder).first?.label, "Built in 1.160")
        let url = folder.appending(path: "Feedback.json")
        try Data("broken".utf8).write(to: url)
        XCTAssertThrowsError(try ProductFeedback.save("Keep", category: "Bug", folder: folder))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "broken")
    }

    func testFeedbackGuide() async throws {
        guard let out = ProcessInfo.processInfo.environment["FEEDBACK_SHOTS"] else { throw XCTSkip("Guide only") }
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let example = "Make the marker button easier to find."
        for (i, tip) in ["Click Feedback in the sidebar.", "Describe one change and click Queue feedback.", "Check the status here or in What’s New."].enumerated() {
            if i == 2 { _ = try ProductFeedback.save(example, category: "Improvement", folder: folder) }
            let screen = VStack(spacing: 24) {
                FeedbackSheet(folder: folder, draft: i == 1 ? example : "").background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                Text(tip).font(.title2.bold())
            }.frame(width: 1280, height: 720).background(Color.indigo.gradient).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: screen)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = host
            defer { w.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/feedback-\(i).png"))
        }
    }
}
