import AppKit
import Capture
import Combine
import SwiftUI

struct SessionEnd: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("End Session").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 92, height: 28).background(Kit.stop, in: Capsule()).contentShape(Capsule())
        }
        .endTarget(.session)
        .buttonStyle(.plain).focusable(false).howTo("End a room's recording", "Ask before saving this session. The room stays open.")
    }
}

@MainActor final class FloatingControls: ObservableObject {
    unowned let app: AppModel
    private var panel: SnippetPanel?
    private var question: SnippetPanel?
    private var displayed: EndQuestion?
    private var origin: CGPoint?
    private var watching = Set<AnyCancellable>()
    // Tests can inspect the real panels without putting them on the desktop.
    var orderFront: ((SnippetPanel) -> Void)? = SnippetWindows.isOff ? nil : { $0.orderFrontRegardless() }
    @Published private(set) var showing = false

    init(_ app: AppModel) {
        self.app = app
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSApplication.didHideNotification, NSApplication.didUnhideNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            center.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self else { return }
                if let window = note.object as? NSWindow, window !== self.app.window { return }
                self.sync()
            }.store(in: &watching)
        }
    }

    // Only the explicit window button changes Studio's visibility.
    func show() {
        guard app.isTaking, app.present.phase == .off, !SnippetWindows.isOff else { return }
        app.hideWindow()
    }

    func needed(active: Bool, minimized: Bool) -> Bool {
        app.isTaking && app.present.phase == .off &&
            (app.windowAway || app.looking != nil || !active || minimized)
    }

    func sync() {
        guard let orderFront, let window = app.window,
              needed(active: NSApp.isActive && !NSApp.isHidden, minimized: window.isMiniaturized) else {
            dismiss()
            if !app.isTaking { origin = nil }
            return
        }
        if panel == nil {
            let host = SnippetHost(rootView: MiniTransport(app: app))
            host.drags = true
            let new = SnippetPanel(host, level: .floating, moves: true)
            if let room = (window.screen ?? NSScreen.main)?.visibleFrame {
                let start = origin ?? CGPoint(x: room.midX - new.frame.width / 2, y: room.maxY - 72)
                let screen = NSScreen.screens.first { $0.visibleFrame.contains(start) }?.visibleFrame ?? room
                new.setFrameOrigin(SnippetPlaces.kept(CGRect(origin: start, size: new.frame.size), in: screen).origin)
            }
            panel = new
            orderFront(new)
            showing = true
        }
        updateQuestion()
    }

    // Keep the other app active while confirming End Session. Neither panel takes keys.
    func updateQuestion() {
        guard let panel, let end = app.ending, end.byControls else {
            question?.close()
            question = nil
            return
        }
        guard question == nil || displayed != end else { return }
        question?.close()
        displayed = end
        let card = EndCard(question: end, keep: app.keepRecording, yes: app.endAnyway, discard: app.discardSession)
            .padding(16).icy(18).environment(\.colorScheme, .dark)
        let prompt = SnippetPanel(SnippetHost(rootView: card), level: .floating)
        let room = panel.screen?.visibleFrame ?? panel.frame
        let above = panel.frame.maxY + 8
        let point = CGPoint(x: panel.frame.midX - prompt.frame.width / 2,
                            y: above + prompt.frame.height <= room.maxY ? above : panel.frame.minY - prompt.frame.height - 8)
        prompt.setFrameOrigin(SnippetPlaces.kept(CGRect(origin: point, size: prompt.frame.size), in: room).origin)
        question = prompt
        orderFront?(prompt)
    }

    private func dismiss() {
        guard let panel else { return }
        origin = panel.frame.origin
        question?.close()
        question = nil
        panel.close()
        self.panel = nil
        showing = false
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
            item(PresenterModeButton.icon, "Presenter mode") { app.backToTake(); app.showWindow(); app.present.toggle() }
            item("plus.rectangle.on.rectangle", "Add screen") { app.scene.pickScreens() }
            item("camera", "Copy screenshot") { app.copyDisplay() }
            item("arrow.uturn.backward", "Back to Studio") { app.showWindow(); app.backToTake() }
        }
        .padding(.horizontal, 12).frame(height: 44).foregroundStyle(.white).icy(22)
        .environment(\.colorScheme, .dark)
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
