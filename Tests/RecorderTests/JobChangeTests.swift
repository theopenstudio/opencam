@testable import Document
@testable import Jobs
@testable import Recorder
import AppKit
import SwiftUI
import XCTest

/// "Say what to change", used as a person does: a click in the box, typing, then the arrow or Return. The window can't be seen: it is clear, and far off the screen.
@MainActor
final class JobChangeTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    override func setUp() async throws {
        root = fm.temporaryDirectory.appendingPathComponent("change-" + UUID().uuidString).resolvingSymlinksInPath()
        try Package.create(root.appendingPathComponent("Inbox.ftc"))
    }
    /// The jobs belong to the whole app. One left to review keeps Home there, for every test after this one.
    override func tearDown() async throws {
        try? fm.removeItem(at: root)
        let jobs = AppModel.shared.jobs
        jobs.refresh()
        for _ in 0..<100 where !jobs.all.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(jobs.all.isEmpty, "The job is still in the app after its folder is gone")
    }

    private func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }

    func testTheBoxSends() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, jobs = model.jobs, size = CGSize(width: 1440, height: 900)
        let found = try JobStore(root: root).make(Job(sentence: "Add overlays to this take, as my notes ask."), in: root.appendingPathComponent("Inbox.ftc"))
        try JobStore.change(found.folder) { $0.state = .toReview; $0.session = "s" }
        jobs.use(root, notes: root.appendingPathComponent("notes"))
        for _ in 0..<60 where jobs.all.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        jobs.open(found.id)
        model.room = .jobs
        let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        w.alphaValue = 0
        w.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        w.orderFrontRegardless()
        defer { w.close(); jobs.close(); model.room = .record }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        func event(_ t: NSEvent.EventType, _ p: CGPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        // Both through the app's queue, as a mouse sends them. A button up put there on its own can be left over, and spoils the next click.
        func click(_ p: CGPoint) async throws {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { NSApp.postEvent(event(t, p), atStart: false) }
            while let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.2), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
            try await Task.sleep(for: .milliseconds(300))
        }
        func said() -> [String] { JobStore.read(found.folder)!.job.changes.map(\.text) }
        let field = try XCTUnwrap(all(host).compactMap { $0 as? NSTextField }.last(where: \.isEditable)), box = field.convert(field.bounds, to: nil)
        for x in [box.minX + 8, box.midX, box.maxX - 8] {
            w.makeFirstResponder(nil)
            // Longer than a double click: a second click right after the box lost the cursor isn't a new one.
            try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.2))
            try await click(CGPoint(x: x, y: box.midY))
            XCTAssertTrue(w.firstResponder is NSTextView, "A click in the box doesn't put you in it")
        }
        func type(_ words: String) throws {
            let editor = try XCTUnwrap(w.firstResponder as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(words, replacementRange: editor.selectedRange())
        }
        let was = UserDefaults.standard.object(forKey: JobCenter.isOnKey)
        defer { UserDefaults.standard.set(was, forKey: JobCenter.isOnKey) }
        // Refused: it says why on the page, and what was typed stays.
        UserDefaults.standard.set(false, forKey: JobCenter.isOnKey)
        try type("Make the door slower")
        try await Task.sleep(for: .milliseconds(300))
        let arrow = CGPoint(x: box.maxX + 10 + 14, y: box.midY)
        try await click(arrow)
        XCTAssertEqual(jobs.refused?.id, found.id, "The arrow did nothing")
        XCTAssertEqual(field.stringValue, "Make the door slower")
        XCTAssertNil(w.attachedSheet)
    }
}
