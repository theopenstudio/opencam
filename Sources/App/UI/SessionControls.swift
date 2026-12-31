import AppKit
import Capture
import SwiftUI

struct SessionEnd: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("End Session").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 92, height: 28).background(Kit.stop, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).howTo("End a room's recording", "Ask before saving this session. The room stays open.")
    }
}

@MainActor final class FloatingControls {
    unowned let app: AppModel
    private var panel: SnippetPanel?

    init(_ app: AppModel) { self.app = app }

    func show() {
        guard app.isTaking, !app.present.isAway, !SnippetWindows.isOff else { return }
        let host = SnippetHost(rootView: MiniTransport(app: app))
        host.drags = true
        let new = SnippetPanel(host, level: .floating, moves: true)
        if let room = app.window?.screen?.visibleFrame {
            new.setFrameOrigin(CGPoint(x: room.midX - new.frame.width / 2, y: room.maxY - 72))
        }
        panel?.close()
        panel = new
        new.orderFrontRegardless()
        app.hideWindow()
    }

    func dismiss() {
        panel?.close()
        panel = nil
    }
}

struct MiniTransport: View {
    @ObservedObject var app: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.quiet)
            PillTime(clock: app.clock, paused: app.state == .paused)
            SessionEnd { app.end(.session) }
            item(app.state == .paused ? "play.fill" : "pause.fill", app.state == .paused ? "Resume" : "Pause") { app.pressPause() }
            item(app.muted ? "mic.slash.fill" : "mic.fill", app.muted ? "Unmute" : "Mute") { app.toggleMute() }
            item("bookmark.fill", "Marker") { app.marker() }
            item(PresenterModeButton.icon, "Presenter mode") { app.showWindow(); app.present.toggle() }
            item("plus.rectangle.on.rectangle", "Add screen") { app.scene.pickScreens() }
            item("camera", "Copy screenshot") { app.copyDisplay() }
            item("arrow.uturn.backward", "Back to Studio") { app.showWindow(); app.backToTake() }
        }
        .padding(.horizontal, 12).frame(height: 44).foregroundStyle(.white).icy(22)
        .environment(\.colorScheme, .dark)
        .onChange(of: app.isTaking) { _, taking in if !taking { app.showWindow(front: false) } }
    }

    private func item(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 26, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}

extension AppModel {
    func copyDisplay() {
        guard !SnippetWindows.isOff, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
              let id = screen.displayID else { return }
        Task {
            let image = await ScreenCapture.still(of: id, width: CGDisplayPixelsWide(id))
            let copied = image.map { picture in
                NSPasteboard.general.clearContents()
                return NSPasteboard.general.writeObjects([NSImage(cgImage: picture, size: .zero)])
            } ?? false
            let message = copied ? "Screenshot copied" : "Could not copy this screen"
            if present.isOn { present.say(copied ? .done(message) : .cant(message)) } else { show(message) }
        }
    }
}
