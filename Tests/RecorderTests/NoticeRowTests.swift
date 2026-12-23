import AppKit
import SwiftUI
import XCTest
@testable import Recorder

@MainActor
final class NoticeRowTests: XCTestCase {
    private final class Model: ObservableObject {
        @Published var identity = "camera A:1920x1080"
        @Published var message = "Recording at 1920x1080. Your camera also has 4K."
        @Published var visible = true
        var dismissed = 0
        var opened = 0
    }

    private struct Notices: View {
        @ObservedObject var model: Model

        var body: some View {
            VStack(spacing: 0) {
                NoticeRow(message: model.message, kind: .careful, identity: model.identity, visible: model.visible,
                          onDismiss: { model.dismissed += 1 }, extra: Button("Camera settings") { model.opened += 1 })
                Spacer(minLength: 0)
            }
            .frame(width: 800, height: 100)
            .preferredColorScheme(.dark)
        }
    }

    func testDismissalSurvivesUpdatesAndNewIdentityShowsAgain() async throws {
        _ = NSApplication.shared
        let model = Model()
        let host = FirstMouse(rootView: Notices(model: model))
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 800, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.close() }

        func settle() async throws {
            try await Task.sleep(for: .milliseconds(200))
            host.layoutSubtreeIfNeeded()
        }

        // The close button is 24 points wide, 10 points from the trailing edge, in a 44-point banner.
        func click(_ x: Double) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 78),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
            try await settle()
        }

        try await settle()
        if let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try XCTUnwrap(image.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("notification.png"))
        }
        try await click(700)
        XCTAssertEqual(model.opened, 1)
        XCTAssertEqual(model.dismissed, 0)
        try await click(778)
        XCTAssertEqual(model.dismissed, 1)

        model.message = "Updated wording for the same event."
        try await settle()
        model.visible = false
        try await settle()
        model.visible = true
        try await settle()
        try await click(778)
        XCTAssertEqual(model.dismissed, 1, "The dismissed banner must stay hidden through updates and room changes.")

        model.identity = "camera B:1920x1080"
        try await settle()
        try await click(778)
        XCTAssertEqual(model.dismissed, 2, "A new event must have its own visible dismiss control.")
    }
}
