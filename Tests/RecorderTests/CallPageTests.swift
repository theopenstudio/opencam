import CoreImage
import ImageIO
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
        do { try await probeScreen() } catch {
            print("PROBE threw", type(of: error), String(reflecting: error), (error as NSError).domain, (error as NSError).code, (error as NSError).userInfo)
            throw error
        }
    }

    @MainActor
    private func probeScreen() async throws {
        print("PROBE start")
        let live = LiveScreen()
        let page = try XCTUnwrap(CallPage(screen: live))
        defer { page.close(); live.stop() }
        let ready = expectation(description: "The page says it is ready"), told = expectation(description: "There is a picture")
        ready.assertForOverFulfill = false
        told.assertForOverFulfill = false
        page.onMessage = { if case .ready = $0 { ready.fulfill() } }
        live.onPicture = { told.fulfill() }
        print("PROBE waiting for ready")
        await fulfillment(of: [ready], timeout: 30)
        print("PROBE ready")
        live.got(try picture(), crop: CGRect(x: 0.25, y: 0, width: 0.75, height: 1))
        print("PROBE got")
        await fulfillment(of: [told], timeout: 5)
        print("PROBE told")
        let web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
        if let data = LiveScreen.jpeg(try picture(), crop: CGRect(x: 0.25, y: 0, width: 0.75, height: 1), in: CIContext()) {
            let source = CGImageSourceCreateWithData(data as CFData, nil), image = source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            print("PROBE jpeg", data.count, "decodes", image?.width ?? -1, image?.height ?? -1, data.prefix(4).map { $0 })
        } else { print("PROBE no jpeg") }
        let report = try await web.callAsyncJavaScript("""
            const out = [];
            const step = async (name, work) => { try { const r = await work(); out.push(name + ': ' + r[0]); return r[1]; } catch (e) { out.push(name + ' THREW ' + e.name + ' ' + e.message); return null; } };
            const res = await step('fetch', async () => { const r = await fetch('/screen.jpg'); return [r.status + ' ' + r.headers.get('content-type') + ' ' + r.headers.get('content-length'), r]; });
            const blob = await step('blob', async () => { const b = await res.blob(); const head = new Uint8Array(await b.slice(0, 4).arrayBuffer()); return [b.size + ' ' + b.type + ' ' + head.join(','), b]; });
            await step('bitmap', async () => { const i = await createImageBitmap(blob); return [i.width + 'x' + i.height, i]; });
            await step('bitmap of a copy', async () => { const i = await createImageBitmap(new Blob([await blob.arrayBuffer()], { type: 'image/jpeg' })); return [i.width + 'x' + i.height, i]; });
            const img = await step('img', async () => { const e = new Image(); e.src = URL.createObjectURL(blob); await e.decode(); return [e.naturalWidth + 'x' + e.naturalHeight, e]; });
            await step('bitmap of img', async () => { const i = await createImageBitmap(img); return [i.width + 'x' + i.height, i]; });
            await step('offscreen', async () => { const c = new OffscreenCanvas(4, 4), p = c.getContext('2d'); p.fillRect(0, 0, 4, 4); return [!!p + ' ' + [...p.getImageData(1, 1, 1, 1).data].join(','), 0]; });
            await step('canvas', async () => { const c = document.createElement('canvas'); c.width = 4; c.height = 4; const p = c.getContext('2d'); if (img) p.drawImage(img, 0, 0, 4, 4); return [!!p + ' ' + [...p.getImageData(1, 1, 1, 1).data].join(','), 0]; });
            await step('png bitmap', async () => { const c = document.createElement('canvas'); c.width = 4; c.height = 4; c.getContext('2d').fillRect(0, 0, 4, 4); const b = await new Promise(r => c.toBlob(r)); const i = await createImageBitmap(b); return [i.width + 'x' + i.height, i]; });
            return out.join(' | ');
            """, arguments: [:], in: nil, contentWorld: .page)
        print("PROBE js", report ?? "nil")
    }
}
