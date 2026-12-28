import WebKit
import XCTest
@testable import Call
@testable import Recorder

/// The call's page in the web view OpenCam runs it in, without a call: no window, no camera, no mic and no sound.
final class CallPageTests: XCTestCase {
    @MainActor
    func testThePageStartsAndMayUseTheCamera() async throws {
        let page = try XCTUnwrap(CallPage(), "The call page isn't in Resources/Call")
        defer { page.close() }
        let ready = expectation(description: "The page says it is ready")
        ready.assertForOverFulfill = false
        page.onMessage = { if case .ready = $0 { ready.fulfill() } }
        await fulfillment(of: [ready], timeout: 30)

        // WebKit offers the camera and mic only to a page it trusts, as it does localhost.
        let web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
        let trusted = try await web.callAsyncJavaScript("return window.isSecureContext && !!navigator.mediaDevices?.getUserMedia", arguments: [:], in: nil, contentWorld: .page)
        XCTAssertEqual(trusted as? Bool, true)
        // WebKit asks OpenCam before the camera and mic, so this has to be the name it calls.
        XCTAssertTrue(page.responds(to: NSSelectorFromString("webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:")))
        let offset = await page.clockOffset()
        XCTAssertNotNil(offset)
    }

    /// Red over blue, with a black edge at the left that isn't part of the screen.
    private func picture() throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 400, 200, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)), row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<200 {
            for x in 0..<400 {
                let p = base.advanced(by: y * row + x * 4).assumingMemoryBound(to: UInt8.self)
                (p[0], p[1], p[2], p[3]) = x < 100 ? (0, 0, 0, 255) : y < 100 ? (0, 0, 255, 255) : (255, 0, 0, 255)
            }
        }
        return buffer
    }

    /// The page gets the shared screen the right way up, without its empty edge, and is told when it is still the same.
    @MainActor
    func testThePageGetsTheSharedScreen() async throws {
        let live = LiveScreen()
        let page = try XCTUnwrap(CallPage(screen: live))
        defer { page.close(); live.stop() }
        let ready = expectation(description: "The page says it is ready"), told = expectation(description: "There is a picture")
        ready.assertForOverFulfill = false
        told.assertForOverFulfill = false
        page.onMessage = { if case .ready = $0 { ready.fulfill() } }
        live.onPicture = { told.fulfill() }
        await fulfillment(of: [ready], timeout: 30)
        live.got(try picture(), crop: CGRect(x: 0.25, y: 0, width: 0.75, height: 1))
        await fulfillment(of: [told], timeout: 5)
        let web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
        // GitHub's Mac is a virtual one, where WebKit can't read a canvas back: every 2D canvas there throws
        // InvalidStateError, also one with nothing of ours on it.
        let canRead = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true"
        let seen = try await web.callAsyncJavaScript("""
            const first = await fetch('/screen.jpg'), image = await createImageBitmap(await first.blob());
            const pixels = [];
            if (canRead) {
                const canvas = new OffscreenCanvas(image.width, image.height), pen = canvas.getContext('2d');
                pen.drawImage(image, 0, 0);
                pixels.push(...pen.getImageData(10, 20, 1, 1).data, ...pen.getImageData(10, 180, 1, 1).data);
            }
            const again = await fetch('/screen.jpg');
            return [first.status, image.width, image.height, again.status, ...pixels];
            """, arguments: ["canRead": canRead], in: nil, contentWorld: .page) as? [Int]
        let all = try XCTUnwrap(seen)
        XCTAssertEqual(Array(all.prefix(4)), [200, 300, 200, 204])
        if !canRead { throw XCTSkip("GitHub's virtual Mac can't read a canvas back, so the colors are checked on a real Mac only. The rest passed.") }
        XCTAssertGreaterThan(all[4], 200, "Red at the top: \(all)")
        XCTAssertLessThan(all[6], 60)
        XCTAssertLessThan(all[8], 60, "Blue at the bottom: \(all)")
        XCTAssertGreaterThan(all[10], 200)
    }
}
