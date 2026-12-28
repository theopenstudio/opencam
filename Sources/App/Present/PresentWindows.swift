import AppKit
import AVFoundation
import Capture
import SwiftUI

/// Your face, and a rim on every monitor that is recorded. `sync` makes them what the model says. Neither is ever in the recording: all of OpenCam is left out of it.
@MainActor
final class PresentWindows: NSObject, NSWindowDelegate {
    private unowned let model: PresentModel
    /// By the monitor each is on.
    private(set) var rims: [CGDirectDisplayID: SnippetPanel] = [:]
    private(set) var face: SnippetPanel?
    private var placing = false, isHidden = false
    private var settling: Timer?
    private var back: NSObjectProtocol?
    /// Your camera, from the frames the take gets anyway.
    private lazy var picture: AVSampleBufferDisplayLayer = {
        let layer = camera?.faceDisplay ?? AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspectFill
        return layer
    }()
    private var camera: CaptureEngine? { model.app.engine as? CaptureEngine }

    init(_ model: PresentModel) { self.model = model }

    /// What there should be: a rim around each recorded monitor, and one face.
    var wanted: (rims: [CGDirectDisplayID: CGRect], face: CGRect?) {
        guard model.isOn else { return ([:], nil) }
        return (Dictionary(model.monitors.map { ($0.id, $0.frame) }) { a, _ in a }, model.showsFace ? model.circle : nil)
    }

    /// It is being dragged, or was a moment ago.
    var isDragging: Bool { settling?.isValid == true }

    func sync() {
        camera?.showsFace = model.showsFace
        guard !SnippetWindows.isOff else { return }
        guard model.isOn else { return close() }
        let wanted = wanted
        for (id, edge) in rims where wanted.rims[id] == nil {
            remove(edge)
            rims[id] = nil
        }
        for (id, frame) in wanted.rims {
            let old = rims[id], edge = old ?? Self.makeRim()
            if old == nil || edge.frame != frame { edge.setFrame(frame, display: true) }
            edge.orderFrontRegardless()
            rims[id] = edge
        }
        guard let at = wanted.face else { face?.orderOut(nil); return }
        let circle = face ?? makeFace(picture)
        circle.delegate = self
        placing = true
        circle.setFrame(at, display: true)
        placing = false
        circle.orderFrontRegardless()
        face = circle
    }

    private func remove(_ rim: SnippetPanel) {
        (rim.contentView as? PresentRim)?.stop()
        rim.orderOut(nil)
    }

    /// The big window first, so there is always one.
    private func close() {
        settling?.invalidate()
        if isHidden || back != nil { showMain() }
        for edge in rims.values { remove(edge) }
        face?.orderOut(nil)
        (rims, face) = ([:], nil)
    }

    /// Over everything on that monitor, and every click goes through it.
    static func makeRim() -> SnippetPanel {
        let new = SnippetPanel(PresentRim(still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion), level: .screenSaver)
        new.ignoresMouseEvents = true
        return new
    }

    func makeFace(_ picture: AVSampleBufferDisplayLayer) -> SnippetPanel {
        let view = SnippetFaceView(picture)
        view.toolTip = "Drag your face to where you want it in the video. Right-click for more."
        view.makeMenu = { [weak model] in
            let menu = NSMenu()
            if let model { model.fill(menu, with: model.menu) }
            return menu
        }
        view.controls = SnippetHost(rootView: PresentControls(app: model.app))
        return SnippetPanel(view, level: .init(NSWindow.Level.screenSaver.rawValue + 1), moves: true)
    }

    // MARK: Dragging

    func windowDidMove(_ notification: Notification) {
        guard !placing, let face, notification.object as? NSWindow === face else { return }
        model.faceMoved(to: face.frame)
        settle()
    }

    /// Dragged past the edge, it is at the edge in the video. Once the mouse is up it's there on the monitor too.
    private func settle() {
        settling?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
                t.invalidate()
                self?.sync()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settling = timer
    }

    // MARK: OpenCam's own window

    /// Hidden, never closed: closing it ends a take. A window that fills the display has to leave that first, or macOS doesn't hide it.
    func hideMain() {
        guard !SnippetWindows.isOff else { return }
        back = NotificationCenter.default.addObserver(forName: NSApplication.didUnhideNotification, object: NSApp, queue: .main) { [weak self] _ in
            // By the Dock, or by switching to it: the person wants it back.
            MainActor.assumeIsolated { if self?.isHidden == true { self?.model.back() } }
        }
        Task {
            let full = model.app.full
            if full.on { full.leave() } else if full.isFull() { full.toggle() }
            for turn in 0..<2 where full.isFull() {
                for _ in 0..<50 where full.isFull() { try? await Task.sleep(for: .milliseconds(50)) }
                if turn == 0, full.isFull() { full.toggle() }
            }
            guard model.isOn else { return }
            isHidden = true
            NSApp.hide(nil)
        }
    }

    private func showMain() {
        if let back { NotificationCenter.default.removeObserver(back) }
        back = nil
        isHidden = false
        SnippetModel.shared.windows.openMain()
    }
}

/// On the face while the mouse is there: stop and pause, as on the pill of a quick recording.
struct PresentControls: View {
    @ObservedObject var app: AppModel

    var body: some View {
        let paused = app.state == .paused
        HStack(spacing: 7) {
            RecordStop(tip: "Stop and save. Or press \(SnippetKey.record.shown).") { app.stop() }
            RecordPause(paused: paused, back: .black.opacity(0.62)) { app.togglePause() }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}
