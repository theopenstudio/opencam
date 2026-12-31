import AppKit
import WebKit

/// Take a small still from a guest tile the call already draws in Presenter.
@MainActor
enum PresenterGuestThumbnail {
    static func read(page: NSView, in window: NSWindow, tile: CGRect, _ done: @escaping (CGImage?) -> Void) {
        guard let web = page.subviews.compactMap({ $0 as? WKWebView }).first, web.window === window else { return done(nil) }
        let inWeb = web.convert(window.convertFromScreen(tile), from: nil).intersection(web.bounds)
        guard inWeb.width >= 2, inWeb.height >= 2 else { return done(nil) }
        let setup = WKSnapshotConfiguration()
        setup.rect = web.isFlipped ? inWeb : CGRect(x: inWeb.minX, y: web.bounds.height - inWeb.maxY, width: inWeb.width, height: inWeb.height)
        setup.snapshotWidth = 200
        setup.afterScreenUpdates = false
        web.takeSnapshot(with: setup) { image, _ in
            done(image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        }
    }
}
