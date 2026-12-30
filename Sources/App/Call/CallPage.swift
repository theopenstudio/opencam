import AppKit
import Call
import CoreMedia
import WebKit

/// The host page (`Resources/Call`, built from `Web/`), which runs the call inside OpenCam and shows the guests in their card.
/// It comes from the app, never from the web: `PageFiles` hands it to WebKit as opencam-call://localhost/. WebKit lets a page use
/// the camera and mic only over https or from localhost, and a page opened as a file is neither.
/// See Web/README.md, "Running the host page inside OpenCam".
@MainActor
final class CallPage: NSObject, WKUIDelegate, WKNavigationDelegate {
    /// Holds the page. It takes no clicks, so the card's menu under it works.
    let view = PassThrough()
    private let web: WKWebView
    /// Every message the page sends, checked.
    var onMessage: ((ToApp) -> Void)?

    /// In the app, or beside the sources when run from the repo. A release never looks there.
    nonisolated static var folder: URL? {
        var all = [Bundle.main.resourceURL?.appendingPathComponent("Call")].compactMap { $0 }
        #if DEBUG
        all.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Call"))
        #endif
        return all.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path) }
    }

    /// nil: the page isn't in the app.
    init?(files: URL? = CallPage.folder, screen: LiveScreen? = nil) {
        guard let folder = files else { return nil }
        let config = WKWebViewConfiguration()
        // Guests play without a click.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.setURLSchemeHandler(PageFiles(folder: folder, screen: screen), forURLScheme: PageFiles.scheme)
        let handler = Handler()
        config.userContentController.add(handler, name: "opencam")
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        keepRunning()
        handler.page = self
        web.uiDelegate = self
        web.navigationDelegate = self
        // See-through where the page draws nothing: with guests in places of their own, what is under shows between them.
        web.underPageBackgroundColor = .clear
        web.autoresizingMask = [.width, .height]
        web.frame = view.bounds
        view.addSubview(web)
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        web.load(URLRequest(url: PageFiles.home))
    }

    /// WebKit pauses a page nobody can see: it opens no camera or mic, and its pictures stop. But a call goes on while slides or
    /// a browser cover OpenCam. WebKit has switches for that with no public name, so each is used only if it's there.
    private func keepRunning() {
        func set(_ object: NSObject, _ name: String, _ on: Bool) {
            let selector = Selector((name))
            guard object.responds(to: selector), let method = object.method(for: selector) else { return NSLog("OpenCam call: WebKit has no %@", name) }
            unsafeBitCast(method, to: (@convention(c) (NSObject, Selector, Bool) -> Void).self)(object, selector, on)
        }
        set(web, "_setDrawsBackground:", false)
        set(web, "_setWindowOcclusionDetectionEnabled:", false)
        let preferences = web.configuration.preferences
        preferences.inactiveSchedulingPolicy = .none
        set(preferences, "_setPageVisibilityBasedProcessSuppressionEnabled:", false)
        set(preferences, "_setHiddenPageDOMTimerThrottlingEnabled:", false)
    }

    /// Whether a covered window pauses the page. nil: this WebKit can't say.
    var pausesWhenCovered: Bool? {
        let selector = Selector(("_windowOcclusionDetectionEnabled"))
        guard web.responds(to: selector), let method = web.method(for: selector) else { return nil }
        return unsafeBitCast(method, to: (@convention(c) (NSObject, Selector) -> Bool).self)(web, selector)
    }

    /// Lets go of the camera and mic, and the page.
    func close() {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "opencam")
        web.uiDelegate = nil
        web.navigationDelegate = nil
        web.setCameraCaptureState(.none, completionHandler: nil)
        web.setMicrophoneCaptureState(.none, completionHandler: nil)
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
    }

    func send(_ message: FromApp) {
        // Only what kind of message it is: the one that joins has the host's pass in it.
        let kind = message.message["type"] as? String ?? ""
        web.callAsyncJavaScript("window.opencam.receive(message)", arguments: ["message": message.message], in: nil, in: .page) { result in
            if case let .failure(error) = result { NSLog("OpenCam call: could not tell the page %@: %@", kind, error.localizedDescription) }
        }
    }

    /// One guest's place, as `.places` has it, and the size of its round corners in points.
    struct Tile: Equatable {
        var part: CGRect
        var radius: Double
    }

    /// The page draws its guests in the order they came. Where one lies over another, this says who is in front, by the places they were just given.
    func stack(_ tiles: [Tile]) {
        let all = tiles.map { ["x": Double($0.part.minX) * 100, "y": Double($0.part.minY) * 100, "w": Double($0.part.width) * 100, "r": $0.radius] }
        web.callAsyncJavaScript(Self.stacking, arguments: ["all": all], in: nil, in: .page) { _ in }
    }

    static let stacking = """
    for (const tile of document.querySelectorAll('#guests > .tile')) {
      const near = (a, b) => Math.abs(parseFloat(a) - b) < 0.001, s = tile.style;
      const i = all.findIndex((t) => near(s.left, t.x) && near(s.top, t.y) && near(s.width, t.w));
      s.zIndex = i < 0 ? '' : String(i + 1);
      s.borderRadius = i < 0 || !all[i].r ? '' : all[i].r + 'px';
    }
    """

    /// The page's clock minus the Mac's (`CMClockGetHostTimeClock`), in milliseconds: the quickest of five asks, read halfway.
    func clockOffset() async -> Double? {
        var best: (offset: Double, took: Double)?
        for _ in 0..<5 {
            let before = Self.macMilliseconds()
            guard let answer = try? await web.callAsyncJavaScript("return window.opencam.now()", arguments: [:], in: nil, contentWorld: .page),
                  let page = (answer as? NSNumber)?.doubleValue else { continue }
            let after = Self.macMilliseconds()
            if best.map({ after - before < $0.took }) ?? true { best = (page - (before + after) / 2, after - before) }
        }
        return best?.offset
    }

    nonisolated static func macMilliseconds() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds * 1000 }

    fileprivate func received(_ message: ToApp?) {
        guard let message else { return NSLog("OpenCam call: a message from the page didn't check out") }
        onMessage?(message)
    }

    // MARK: WKUIDelegate

    /// The camera and mic, for this page only.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
                 type: WKMediaCaptureType) async -> WKPermissionDecision {
        frame.isMainFrame && origin.protocol == PageFiles.scheme && origin.host == PageFiles.host ? .grant : .deny
    }

    // MARK: WKNavigationDelegate

    /// It stays on its own page.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        return url.scheme == PageFiles.scheme && url.host == PageFiles.host ? .allow : .cancel
    }

    /// The page's process went away: the call dropped. Loading it again says ready, and the call is joined again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onMessage?(.error(code: "page", message: "The call stopped for a moment. Joining it again.", guest: nil))
        webView.load(URLRequest(url: PageFiles.home))
    }
}

/// Hands the host page's files to WebKit, as opencam-call://localhost/. Only files in the folder, and only to this page.
private final class PageFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "opencam-call"
    /// WebKit lets localhost use the camera and mic, whatever the scheme.
    static let host = "localhost"
    static let home = URL(string: "\(scheme)://\(host)/index.html")!
    private let folder: URL
    /// The shared screen, which isn't a file.
    private let screen: LiveScreen?
    /// Asks for it that WebKit still waits for. One it gave up on may not be answered.
    private var waiting: Set<ObjectIdentifier> = []

    init(folder: URL, screen: LiveScreen?) {
        self.screen = screen
        self.folder = folder.standardizedFileURL
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        if let screen, task.request.url?.host == Self.host, task.request.url?.path == LiveScreen.path { return picture(screen, task) }
        guard let url = task.request.url, url.host == Self.host, let file = file(for: url), let data = try? Data(contentsOf: file) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        let headers = ["Content-Type": Self.type(of: file), "Content-Length": String(data.count), "Cache-Control": "no-store"]
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else {
            return task.didFailWithError(URLError(.cannotParseResponse))
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// Each file is handed over whole, at once. Only the screen's picture takes a moment.
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { waiting.remove(ObjectIdentifier(task)) }

    /// 200 with the new picture, or 204: it is still the last one.
    private func picture(_ screen: LiveScreen, _ task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        waiting.insert(id)
        screen.next { [weak self] data in
            guard let self, waiting.remove(id) != nil, let url = task.request.url else { return }
            let headers = data.map { ["Content-Type": "image/jpeg", "Content-Length": String($0.count), "Cache-Control": "no-store"] } ?? ["Cache-Control": "no-store"]
            guard let response = HTTPURLResponse(url: url, statusCode: data == nil ? 204 : 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
            task.didReceive(response)
            if let data { task.didReceive(data) }
            task.didFinish()
        }
    }

    private func file(for url: URL) -> URL? {
        let path = url.path.isEmpty || url.path == "/" ? "index.html" : String(url.path.drop { $0 == "/" })
        let file = folder.appendingPathComponent(path).standardizedFileURL
        return file.path.hasPrefix(folder.path + "/") ? file : nil
    }

    private static func type(of file: URL) -> String {
        switch file.pathExtension.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "svg": "image/svg+xml"
        case "json": "application/json"
        case "png": "image/png"
        case "woff2": "font/woff2"
        default: "application/octet-stream"
        }
    }
}

/// Holds the page weakly: the page's settings hold their message handler for as long as they live.
private final class Handler: NSObject, WKScriptMessageHandler {
    weak var page: CallPage?
    /// A piece of a guest's recording is about 3 MB of text every 2 seconds, for each guest: read off the main thread, in order.
    private let reading = DispatchQueue(label: "local.recorder.call.reading", qos: .userInitiated)

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        reading.async { [weak self] in
            let read = ToApp.read(body)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.page?.received(read) } }
        }
    }
}

/// Shows what is in it, and takes no clicks: they go to the view under it.
final class PassThrough: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
